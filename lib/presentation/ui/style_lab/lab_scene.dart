part of 'style_lab_page.dart';

extension _SceneDialogs on _LabState {
  Future<void> settings([StyleFrame? record]) async {
    if (widget.busy) return;
    final result = await modal<StyleScene>(
      (ctx, update) => _SceneEditor(
        scene: record?.scene ?? book.scene,
        current: record ?? current,
        pick: widget.pick,
        drop: widget.drop,
      ),
    );
    if (result != null && mounted) change(() => book.scene = result);
  }
}

class _SceneEditor extends StatefulWidget {
  const _SceneEditor({
    required this.scene,
    required this.current,
    required this.pick,
    this.drop,
  });
  final StyleScene scene;
  final StyleFrame? current;
  final Future<Uint8List?> Function() pick;
  final LabDrop? drop;
  @override
  State<_SceneEditor> createState() => _SceneState();
}

class _SceneState extends State<_SceneEditor> with _Controls {
  late ImageParams p = widget.scene.params;
  late final names = List.generate(
    p.characters.length,
    (i) => i < widget.scene.names.length ? widget.scene.names[i] : '',
    growable: true,
  );
  late final hidden = {...widget.scene.hidden};
  late bool sourceEnabled = widget.scene.sourceEnabled;
  int section = 0, role = 0, roleRevision = 0, seedRevision = 0, dimensions = 0;
  String? error;
  ModelSpec get spec => p.modelSpec;
  void edit(ImageParams next) => setState(() {
    p = next.withCompatiblePreciseReferenceModel;
    error = null;
  });
  void save() {
    FocusScope.of(context).unfocus();
    if (!NaiResolutionAdapter.isOfficialImportCompatible(p.width, p.height) ||
        p.width > 4096 ||
        p.height > 4096 ||
        p.seed < -1 ||
        p.seed > 0xffffffff) {
      setState(() => error = l.styleLabInvalid);
      return;
    }
    Navigator.pop(context, StyleScene(p, hidden, names, sourceEnabled));
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 850;
    final tab = section == 3 && !compact ? 0 : section;
    final content = Container(
      color: compact ? null : c.labCompose,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 0),
            child: segments(
              [
                l.modelPreset_tabPrompt,
                '${l.roleCast} ${p.characters.length}',
                l.gwArtRefImages,
                if (compact) l.blocks_miniParams,
              ],
              tab,
              (i) => setState(() => section = i),
              trackColor: c.labField,
              icons: compact
                  ? null
                  : const [UiGlyphs.pencil, UiGlyphs.user, UiGlyphs.image],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              key: ValueKey(tab),
              padding: const EdgeInsets.fromLTRB(22, 15, 22, 18),
              child: switch (tab) {
                1 => roles(),
                2 => references(),
                3 => parameters(),
                _ => prompts(),
              },
            ),
          ),
        ],
      ),
    );
    return popup(
      context,
      l.styleLabScene,
      compact
          ? content
          : Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: content),
                Container(width: 1, color: c.labLine),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(22, 15, 22, 16),
                    child: parameters(),
                  ),
                ),
              ],
            ),
      icon: _Icons.tune,
      subtitle: compact ? null : l.styleLabSceneTip,
      width: 914,
      height: 708,
      note: compact && error == null
          ? null
          : txt(
              error ?? l.styleLabSceneNote,
              12,
              color: error == null ? c.labSoft : c.labHeart,
              lines: 2,
            ),
      footer: button(
        key: const Key('style-save-scene'),
        on: save,
        text: l.styleLabSceneSave,
        primary: true,
        height: 38,
      ),
    );
  }

  Widget label(String title, {Widget? end}) => SizedBox(
    height: 28,
    child: Row(
      spacing: 5,
      children: [
        Expanded(child: txt(title, 13, bold: true, color: c.labInk)),
        if (end != null) end,
      ],
    ),
  );
  Widget preset<V>(
    String name,
    Map<V, String> values,
    V selected,
    ValueChanged<V>? on,
  ) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: [
      txt(name, 12, color: c.labSoft),
      select(values, selected, on, inline: true),
    ],
  );
  Widget prompts() {
    final quality = {
      QualityTagPreset.standard: l.qualityTags_standard,
      if (p.isV5Model) QualityTagPreset.light: l.ucPreset_light,
      QualityTagPreset.none: l.qualityTags_none,
    };
    final uc = {
      for (final type in UcPresets.getPresetsForModel(p.model).keys)
        UcPresets.toApiValue(type): switch (type) {
          UcPresetType.heavy => l.ucPreset_heavy,
          UcPresetType.light => l.ucPreset_light,
          UcPresetType.humanFocus => l.styleLabHuman,
          UcPresetType.furryFocus => l.styleLabFurry,
          UcPresetType.lowQuality => l.ucPreset_lowQuality,
          UcPresetType.badAnatomy => l.ucPreset_badAnatomy,
          UcPresetType.none => l.qualityTags_none,
        },
    };
    final active = p.characters
        .take(spec.maxCharacters)
        .indexed
        .where((e) => !hidden.contains(e.$1) && e.$2.prompt.trim().isNotEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        label(
          l.styleLabSubject,
          end: preset(
            l.qualityTags_label,
            quality,
            p.effectiveQualityTagPreset,
            (v) => edit(
              p.copyWith(
                qualityTagPreset: v,
                qualityToggle: v != QualityTagPreset.none,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        field(
          p.prompt,
          (s) => p = p.copyWith(prompt: s),
          multi: true,
          height: 166,
          key: const Key('style-subject'),
          placeholder: l.generation_pleaseInputPrompt,
        ),
        const SizedBox(height: 15),
        label(
          l.ag_field_negative,
          end: preset<int>(
            l.ucPreset_label,
            uc,
            spec.fixedUcPreset ??
                (uc.containsKey(p.ucPreset)
                    ? p.ucPreset
                    : UcPresets.noneApiValue),
            spec.isTurbo ? null : (v) => edit(p.copyWith(ucPreset: v)),
          ),
        ),
        const SizedBox(height: 8),
        field(
          spec.isTurbo ? '' : p.negativePrompt,
          (s) => p = p.copyWith(negativePrompt: s),
          multi: true,
          height: 138,
          placeholder: spec.isTurbo ? 'Turbo' : l.styleLabNegative,
          key: ValueKey(spec.isTurbo),
          enabled: !spec.isTurbo,
        ),
        const SizedBox(height: 17),
        if (spec.characterPrompts)
          UiPressable(
            onTap: () => setState(() => section = 1),
            builder: (ctx, over) => Container(
              height: 64,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              decoration: surface(
                radius: 12,
                color: over ? c.labPick : c.labHover,
                border: c.labLine,
              ),
              child: Row(
                spacing: 11,
                children: [
                  glyph(UiGlyphs.user, color: c.labTint),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        txt(
                          active.isEmpty
                              ? l.gen_addCharacter
                              : l.styleLabEnabled(active.length),
                          13,
                          bold: true,
                        ),
                        if (active.isNotEmpty)
                          txt(active.first.$2.prompt, 12, color: c.labSoft),
                      ],
                    ),
                  ),
                  glyph(UiGlyphs.chevronRight, size: 13),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Map<(int, int), String> get sizes {
    final groups = [
      (l.battery_regularLabel, 832, 1216, 1024),
      (l.gen_sizeLarge, 1024, 1536, 1472),
      (l.gen_sizeWallpaper, 1088, 1920, 0),
      (l.gen_sizeSmall, 512, 768, 640),
    ];
    final map = <(int, int), String>{};
    for (final (name, w, h, s) in groups) {
      map[(w, h)] = '$name · ${l.gen_portrait}';
      map[(h, w)] = '$name · ${l.gen_landscape}';
      if (s > 0) map[(s, s)] = '$name · ${l.gen_square}';
    }
    map.putIfAbsent((p.width, p.height), () => l.characterCanvas_custom);
    return map;
  }

  void resize(int w, int h) {
    dimensions++;
    edit(p.copyWith(width: w, height: h));
  }

  void seed(int value) {
    seedRevision++;
    edit(p.copyWith(seed: value));
  }

  void reset() {
    seedRevision++;
    edit(
      p.copyWith(
        steps: 28,
        scale: 5,
        cfgRescale: 0,
        sampler: Samplers.kEulerAncestral,
        noiseSchedule: NoiseSchedules.karras,
        seed: -1,
        smeaAuto: true,
        smea: false,
        smeaDyn: false,
        decrisp: false,
        varietyPlus: false,
      ),
    );
  }

  Widget parameters() {
    final samplers = {
      for (final s in Samplers.samplersForModel(p.model))
        s: Samplers.samplerDisplayNames[s] ?? s,
    };
    final model = ImageModels.baseModelForTurboModel(p.model) ?? p.model;
    final mobile = MediaQuery.sizeOf(context).width < 495;
    final modelChoice = select(styleModels, model, (v) {
      final list = Samplers.samplersForModel(v);
      edit(
        p.copyWith(
          model: v,
          sampler: list.contains(p.sampler) ? p.sampler : list.first,
        ),
      );
    });
    final style = Row(
      spacing: 8,
      children: [
        if (spec.v4Prompts)
          Expanded(
            child: segments(
              ['Anime', 'Furry'],
              p.furryMode ? 1 : 0,
              (i) => edit(p.copyWith(furryMode: i == 1)),
            ),
          ),
        if (spec.supportsTurbo)
          button(
            on: p.hasEffectivePreciseReferences
                ? null
                : () => edit(
                    p.copyWith(
                      model: spec.isTurbo
                          ? model
                          : ImageModels.turboModelForModel(model)!,
                    ),
                  ),
            text: 'Turbo',
            font: 12,
            icon: UiGlyphs.bolt,
            selected: spec.isTurbo,
            filled: true,
            color: spec.isTurbo ? c.labTurboFg : null,
            bg: spec.isTurbo ? c.labTurboBg : c.labLow,
            borderColor: spec.isTurbo ? c.labTurboEdge : c.labLine,
          ),
      ],
    );
    final size = select(sizes, (p.width, p.height), (v) => resize(v.$1, v.$2));
    final sizeFields = Row(
      spacing: 7,
      children: [
        Expanded(
          child: field(
            '${p.width}',
            (s) => edit(p.copyWith(width: int.tryParse(s) ?? 0)),
            key: ValueKey('w$dimensions'),
          ),
        ),
        txt('×', 13, color: c.labSoft),
        Expanded(
          child: field(
            '${p.height}',
            (s) => edit(p.copyWith(height: int.tryParse(s) ?? 0)),
            key: ValueKey('h$dimensions'),
          ),
        ),
        button(
          on: () => resize(p.height, p.width),
          icon: UiGlyphs.swap,
          filled: true,
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 9,
      children: [
        Row(
          children: [
            Expanded(child: txt(l.gallery_generationParams, 16, bold: true)),
            button(
              on: reset,
              icon: UiGlyphs.undo,
              text: l.styleLabReset,
              height: 29,
              font: 12,
              color: c.labSoft,
            ),
          ],
        ),
        if (mobile) ...[
          modelChoice,
          style,
        ] else
          Row(
            spacing: 8,
            children: [
              Expanded(child: modelChoice),
              if (spec.v4Prompts) Expanded(child: style),
            ],
          ),
        label(
          l.styleLabSize,
          end: txt('${p.width} × ${p.height} px', 12, color: c.labSoft),
        ),
        if (mobile) ...[
          size,
          sizeFields,
        ] else
          Row(
            spacing: 8,
            children: [
              Expanded(flex: 4, child: size),
              Expanded(flex: 6, child: sizeFields),
            ],
          ),
        label(
          l.gallery_metaSeed,
          end: widget.current == null
              ? null
              : button(
                  on: () => seed(widget.current!.seed),
                  text: l.styleLabSeed,
                  color: c.labTint,
                  font: 12,
                  height: 28,
                ),
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: Container(
                height: 38,
                padding: const EdgeInsets.only(left: 11, right: 3),
                decoration: surface(
                  color: c.labField,
                  border: c.labLine,
                  radius: 9,
                ),
                child: Row(
                  spacing: 7,
                  children: [
                    glyph(
                      p.seed == -1 ? UiGlyphs.dice : UiGlyphs.lock,
                      size: 15,
                      color: p.seed == -1 ? c.labSoft : c.labTint,
                    ),
                    Expanded(
                      child: TextFormField(
                        key: ValueKey('s$seedRevision'),
                        initialValue: p.seed == -1 ? '' : '${p.seed}',
                        onChanged: (s) => edit(
                          p.copyWith(
                            seed: s.trim().isEmpty
                                ? -1
                                : int.tryParse(s.trim()) ?? -2,
                          ),
                        ),
                        style: UiText.mono(
                          13,
                          color: c.labInk,
                          weight: FontWeight.w500,
                        ),
                        cursorColor: c.labTint,
                        decoration: InputDecoration(
                          isDense: true,
                          filled: false,
                          fillColor: Colors.transparent,
                          hoverColor: Colors.transparent,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          hintText: l.styleLabRandom,
                          hintStyle: UiText.sans(13, color: c.labSoft),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    button(
                      on: () => seed(math.Random.secure().nextInt(1 << 32)),
                      icon: UiGlyphs.refresh,
                      height: 30,
                      radius: 7,
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: mobile ? 98 : 126,
              child: segments(
                [l.generation_seedRandom, l.blocks_modeFixed],
                p.seed == -1 ? 0 : 1,
                (v) => seed(
                  v == 0
                      ? -1
                      : p.seed < 0
                      ? widget.current?.seed ??
                            math.Random.secure().nextInt(1 << 32)
                      : p.seed,
                ),
                trackColor: c.labField,
              ),
            ),
          ],
        ),
        Row(
          spacing: 9,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 7,
                children: [
                  label(l.gallery_metaSampler),
                  select<String>(
                    samplers,
                    p.effectiveSampler,
                    spec.isTurbo ? null : (s) => edit(p.copyWith(sampler: s)),
                  ),
                ],
              ),
            ),
            if (spec.noiseSchedule)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 7,
                  children: [
                    label(l.stats_paramsNoise),
                    select(
                      NoiseSchedules.displayNames,
                      p.noiseSchedule,
                      (s) => edit(p.copyWith(noiseSchedule: s)),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 1),
        slider(
          l.gallery_metaSteps,
          p.effectiveSteps.toDouble(),
          spec.isTurbo ? null : (v) => edit(p.copyWith(steps: v.round())),
          min: 1,
          max: 50,
          decimals: 0,
        ),
        slider(
          l.blocks_paramGuidance,
          p.scale,
          (v) => edit(p.copyWith(scale: v)),
          max: 10,
          decimals: 1,
        ),
        if (spec.cfgRescale)
          slider(
            l.gen_cfgRescale,
            p.cfgRescale,
            (v) => edit(p.copyWith(cfgRescale: v)),
          ),
        const SizedBox(height: 1),
        line(),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (spec.transparency)
              toggle(
                l.ag_paramTransparent,
                p.transparentBackground,
                (v) => edit(p.copyWith(transparentBackground: v)),
              ),
            if (spec.varietyPlus)
              toggle(
                'Variety+',
                p.varietyPlus,
                (v) => edit(p.copyWith(varietyPlus: v)),
              ),
            if (p.isV3Model)
              toggle('Decrisp', p.decrisp, (v) => edit(p.copyWith(decrisp: v))),
            if (spec.smea && !p.sampler.startsWith('ddim'))
              preset(
                'SMEA',
                {0: l.styleLabAuto, 1: l.blocks_off, 2: l.set_on, 3: 'DYN'},
                p.smeaAuto
                    ? 0
                    : p.smeaDyn
                    ? 3
                    : p.smea
                    ? 2
                    : 1,
                (v) => edit(
                  p.copyWith(smeaAuto: v == 0, smea: v >= 2, smeaDyn: v == 3),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget slider(
    String text,
    double value,
    ValueChanged<double>? change, {
    double min = 0,
    double max = 1,
    int decimals = 2,
  }) {
    final divisions = ((max - min) * math.pow(10, decimals)).round();
    return SizedBox(
      height: 33,
      child: Row(
        spacing: 10,
        children: [
          SizedBox(width: 74, child: txt(text, 12, color: c.labInk, lines: 2)),
          Expanded(
            child: UiSlider(
              value: ((value - min) / (max - min)).clamp(0.0, 1.0),
              divisions: divisions,
              activeColor: c.labTint,
              onChanged: change == null
                  ? null
                  : (x) => change(
                      double.parse(
                        (min + (max - min) * x).toStringAsFixed(decimals),
                      ),
                    ),
            ),
          ),
          SizedBox(
            width: 58,
            child: _LabNumBox(
              value: value,
              onSubmitted: change,
              min: min,
              max: max,
              decimals: decimals,
            ),
          ),
        ],
      ),
    );
  }

  void updateRole(CharacterPrompt char) {
    final roles = p.characters.toList();
    roles[role] = char;
    edit(p.copyWith(characters: roles));
  }

  void addRole() {
    roleRevision++;
    role = p.characters.length;
    names.add('');
    edit(
      p.copyWith(
        characters: [
          ...p.characters,
          const CharacterPrompt(prompt: ''),
        ],
      ),
    );
  }

  void removeRole() {
    roleRevision++;
    final chars = p.characters.toList()..removeAt(role);
    names.removeAt(role);
    final next = {
      for (final i in hidden)
        if (i != role) i > role ? i - 1 : i,
    };
    hidden
      ..clear()
      ..addAll(next);
    role = math.max(0, role - 1);
    edit(p.copyWith(characters: chars));
  }

  Widget roles() {
    if (!spec.characterPrompts) return txt(l.styleLabPaused, 13, lines: 2);
    final add = button(
      on: p.characters.length >= spec.maxCharacters ? null : addRole,
      icon: UiGlyphs.plus,
      text: l.gen_addCharacter,
      filled: true,
    );
    if (p.characters.isEmpty) {
      return Center(
        child: Padding(padding: const EdgeInsets.only(top: 70), child: add),
      );
    }
    final char = p.characters[role];
    String labelFor(int i) =>
        names[i].isEmpty ? '${l.roleCast} ${i + 1}' : names[i];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 7,
      children: [
        Row(
          spacing: 6,
          children: [
            Expanded(
              child: select(
                {for (var i = 0; i < p.characters.length; i++) i: labelFor(i)},
                role,
                (i) => setState(() => role = i),
              ),
            ),
            add,
            button(icon: UiGlyphs.trash, on: removeRole, tip: l.refs_remove),
          ],
        ),
        if (role >= spec.maxCharacters)
          txt(l.styleLabPaused, 12, color: c.amber, lines: 2),
        field(
          names[role],
          (v) => setState(() => names[role] = v),
          placeholder: l.styleLabRoleName,
          key: ValueKey('name$role-$roleRevision'),
        ),
        label(
          l.gen_characters,
          end: toggle(
            l.modelService_enable,
            !hidden.contains(role),
            (v) => setState(() {
              if (v) {
                hidden.remove(role);
              } else {
                hidden.add(role);
              }
            }),
          ),
        ),
        field(
          char.prompt,
          (s) => updateRole(p.characters[role].copyWith(prompt: s)),
          height: 85,
          multi: true,
          key: ValueKey('pos$role-$roleRevision'),
        ),
        label(l.ag_field_characterNegative),
        field(
          spec.isTurbo ? '' : char.negativePrompt,
          (s) => updateRole(p.characters[role].copyWith(negativePrompt: s)),
          height: 67,
          multi: true,
          enabled: !spec.isTurbo,
          key: ValueKey('neg$role-$roleRevision-${spec.isTurbo}'),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          children: [
            txt(l.gen_positionBoard, 13, bold: true),
            SizedBox(
              width: 205,
              child: segments(
                [l.styleLabAi, l.styleLabManual],
                p.useCoords ? 1 : 0,
                (v) => edit(p.copyWith(useCoords: v == 1)),
              ),
            ),
          ],
        ),
        if (p.useCoords) positioner(char),
      ],
    );
  }

  Widget positioner(CharacterPrompt char) {
    const boardW = 104.0, boardH = 92.0;
    final free = spec.freeformCharacterPosition;
    double snap(double v) => free
        ? (v * 100).round().clamp(0, 100) / 100
        : ((v * 5).floor().clamp(0, 4) * 2 + 1) / 10;
    final x = snap(char.positionX ?? .5), y = snap(char.positionY ?? .5);
    void move(double nx, double ny) =>
        updateRole(char.copyWith(positionX: snap(nx), positionY: snap(ny)));
    void drag(Offset pos) => move(
      (pos.dx / boardW).clamp(0.0, 1.0),
      (pos.dy / boardH).clamp(0.0, 1.0),
    );
    return Row(
      spacing: 12,
      children: [
        GestureDetector(
          onTapDown: (e) => drag(e.localPosition),
          onPanUpdate: (e) => drag(e.localPosition),
          child: MouseRegion(
            cursor: SystemMouseCursors.precise,
            child: Container(
              width: boardW,
              height: boardH,
              clipBehavior: Clip.antiAlias,
              decoration: surface(
                radius: 9,
                color: c.labField,
                border: c.labEdge,
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  if (!free)
                    for (var i = 1; i < 5; i++) ...[
                      Positioned(
                        left: i * boardW / 5,
                        top: 0,
                        bottom: 0,
                        child: Container(width: 1, color: c.labLine),
                      ),
                      Positioned(
                        top: i * boardH / 5,
                        left: 0,
                        right: 0,
                        child: Container(height: 1, color: c.labLine),
                      ),
                    ]
                  else
                    CustomPaint(
                      size: const Size(boardW, boardH),
                      painter: _PositionDotsPainter(c.labEdge),
                    ),
                  Positioned(
                    left: (x * boardW - 6.5).clamp(2.0, boardW - 15.0),
                    top: (y * boardH - 6.5).clamp(2.0, boardH - 15.0),
                    child: Container(
                      width: 13,
                      height: 13,
                      decoration: BoxDecoration(
                        color: c.brand,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: [
                          BoxShadow(
                            color: c.labTint.withValues(alpha: .38),
                            spreadRadius: 3,
                            blurRadius: 2,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: Column(
            spacing: 8,
            children: [
              for (final (axis, value) in [('X', x), ('Y', y)])
                Row(
                  spacing: 8,
                  children: [
                    SizedBox(width: 14, child: txt(axis, 12, color: c.labSub)),
                    Expanded(
                      child: UiSlider(
                        value: free ? value : (value - .1) / .8,
                        divisions: free ? 100 : 4,
                        activeColor: c.labTint,
                        onChanged: (v) {
                          final pos = free ? v : .1 + .8 * v;
                          move(axis == 'X' ? pos : x, axis == 'Y' ? pos : y);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 50,
                      child: _LabNumBox(
                        value: value,
                        min: free ? 0 : .1,
                        max: free ? 1 : .9,
                        decimals: 2,
                        onSubmitted: (v) =>
                            move(axis == 'X' ? v : x, axis == 'Y' ? v : y),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PositionDotsPainter extends CustomPainter {
  _PositionDotsPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var gx = 1; gx < 10; gx++) {
      for (var gy = 1; gy < 10; gy++) {
        canvas.drawCircle(
          Offset(size.width * gx / 10, size.height * gy / 10),
          .9,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_PositionDotsPainter old) => old.color != color;
}
