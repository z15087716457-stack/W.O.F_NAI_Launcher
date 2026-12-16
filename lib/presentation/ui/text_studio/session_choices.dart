part of 'text_studio_view.dart';

extension _SessionChoices on _TextStudioViewState {
  Widget _openingChooser() {
    final a = widget.actions, l = context.l10n, c = context.ui;
    final templates = widget.data.scenarios
        .where((t) => t.mode == TextStoryMode.adventure)
        .toList();
    final save = a.onSaveOpening;
    final story = widget.data.activeStory!;
    final free = story.blocks.every((b) => b.activeText.trim().isEmpty);
    final hasThirdParty = widget.data.availableModels.any(
      (m) => !m.isOfficialNai,
    );

    Future<void> edit([TextScenarioTemplate? template]) async {
      final result = await _runWithModalGuard(
        () => showOpeningEditor(
          context,
          template: template,
          stories: widget.data.stories,
          hasThirdParty: hasThirdParty,
        ),
      );
      if (!mounted || result == null) return;
      final saved = save!(result);
      if (template == null &&
          widget.data.activeStory?.id == story.id &&
          (saved.preferredEngine == TextStoryEngine.officialNai ||
              hasThirdParty)) {
        a.onCreateFromScenario(saved, engine: saved.preferredEngine);
      }
    }

    var query = '';
    void preview(TextScenarioTemplate tpl) {
      _openScenarioPreviewDialog(tpl, hasThirdParty: hasThirdParty);
    }

    Widget action(
      String glyph,
      String label,
      VoidCallback select, {
      bool checked = false,
    }) => UiBtn(
      tone: UiBtnTone.ghost,
      expand: true,
      onTap: () {
        _dismissPopover();
        select();
      },
      children: [
        UiGlyph(glyph),
        Expanded(
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        if (checked) UiGlyph(UiGlyphs.check, color: c.accent),
      ],
    );
    return UiPopoverSurface(
      width: 286,
      padding: const EdgeInsets.all(5),
      child: StatefulBuilder(
        builder: (context, refresh) {
          final entries = templates.where(
            (t) => [
              t.title,
              t.genre,
              t.tags,
              t.characterName,
              t.description,
            ].any((v) => v.toLowerCase().contains(query)),
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              action(freeOpeningGlyph, l.rpFreeStart, () {
                if (!free) {
                  a.onCreateStory(
                    mode: TextStoryMode.adventure,
                    title: l.wlNewAdventure,
                    opening: '',
                    engine: TextStoryEngine.thirdParty,
                  );
                }
              }, checked: free),
              if (templates.length > 6)
                UiSearchField(
                  value: query,
                  hint: l.rpOpenings,
                  onChanged: (v) =>
                      refresh(() => query = v.trim().toLowerCase()),
                ),
              if (templates.isNotEmpty) ...[
                Divider(color: c.line, height: 9),
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 268),
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          if (entries.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(
                                l.wlNoMatch,
                                style: UiText.sans(12, color: c.muted),
                              ),
                            ),
                          for (final tpl in entries)
                            UiPressable(
                              key: Key('scenario-preview-${tpl.id}'),
                              onTap: () {
                                _dismissPopover();
                                preview(tpl);
                              },
                              builder: (context, over) => Container(
                                padding: const EdgeInsets.fromLTRB(4, 7, 5, 7),
                                decoration: BoxDecoration(
                                  color: over ? c.hover : null,
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Row(
                                  spacing: 5,
                                  children: [
                                    OpeningIcon(
                                      key: Key('scenario-icon-${tpl.id}'),
                                      template: tpl,
                                      besideRow: () =>
                                          UiPopoverAnchor.beside(context),
                                      onChanged: save == null
                                          ? null
                                          : (icon) =>
                                                save(tpl.copyWith(icon: icon)),
                                    ),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        spacing: 3,
                                        children: [
                                          Text(
                                            tpl.title,
                                            style: UiText.sans(
                                              13,
                                              color: c.ink,
                                              weight: FontWeight.w600,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          Row(
                                            spacing: 6,
                                            children: [
                                              OpeningEngineMark(
                                                tpl.preferredEngine,
                                              ),
                                              Text(
                                                '·',
                                                style: UiText.sans(
                                                  11,
                                                  color: c.faint,
                                                ),
                                              ),
                                              Flexible(
                                                child: Text(
                                                  l.rpOpenerCount(
                                                    tpl.allOpenings.length,
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: UiText.sans(
                                                    11,
                                                    color: c.muted,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (save != null)
                                      IgnorePointer(
                                        ignoring: !over,
                                        child: AnimatedOpacity(
                                          opacity: over ? 1 : 0,
                                          duration:
                                              MediaQuery.disableAnimationsOf(
                                                context,
                                              )
                                              ? Duration.zero
                                              : const Duration(
                                                  milliseconds: 120,
                                                ),
                                          child: UiIconButton(
                                            glyph: UiGlyphs.pencil,
                                            tooltip: l.rpEditOpening,
                                            onPressed: () {
                                              _dismissPopover();
                                              edit(tpl);
                                            },
                                          ),
                                        ),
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
                Divider(color: c.line, height: 9),
              ],
              if (a.onImportSillyTavernCard != null)
                action(UiGlyphs.download, l.rpStCard, () async {
                  final tpl = await a.onImportSillyTavernCard!();
                  if (mounted &&
                      tpl != null &&
                      widget.data.activeStory?.id == story.id) {
                    preview(tpl);
                  }
                }),
              if (save != null) action(UiGlyphs.plus, l.rpNewOpening, edit),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openScenarioPreviewDialog(
    TextScenarioTemplate tpl, {
    required bool hasThirdParty,
  }) async {
    final l = context.l10n;
    final c = context.ui;
    final isAdv = tpl.mode == TextStoryMode.adventure;
    final openings = tpl.allOpenings;
    var openingIdx = 0;
    final defaultPersona = widget.data.personas
        .where((p) => p.isDefault)
        .firstOrNull;
    String? selectedPersonaId = defaultPersona?.id;
    final coverFile = tpl.coverPath != null && File(tpl.coverPath!).existsSync()
        ? File(tpl.coverPath!)
        : null;

    final chosen = await _runWithModalGuard(
      () =>
          showStudioDialog<
            ({TextStoryEngine engine, int openingIndex, String? personaId})
          >(
            context: context,
            builder: (ctx) => StatefulBuilder(
              builder: (ctx, setDialogState) {
                final persona = selectedPersonaId == null
                    ? null
                    : widget.data.personas
                          .where((p) => p.id == selectedPersonaId)
                          .firstOrNull;
                final expander = TextStudioMacroExpander(
                  userName: (persona?.name.trim().isNotEmpty == true)
                      ? persona!.name.trim()
                      : '你',
                  charName: tpl.characterName.trim().isNotEmpty
                      ? tpl.characterName.trim()
                      : tpl.title,
                );
                final currentOpening = openings.isEmpty
                    ? ''
                    : expander.expand(
                        openings[openingIdx.clamp(0, openings.length - 1)],
                      );
                void launch(TextStoryEngine engine) => Navigator.pop(ctx, (
                  engine: engine,
                  openingIndex: openingIdx,
                  personaId: engine == TextStoryEngine.thirdParty
                      ? selectedPersonaId
                      : null,
                ));
                final pi = tpl.supportsThirdParty && hasThirdParty;
                final preferPi =
                    pi && tpl.preferredEngine == TextStoryEngine.thirdParty;
                return StudioDialogFrame(
                  key: Key('scenario-preview-dialog-${tpl.id}'),
                  title: tpl.title,
                  width: 550,
                  closeTooltip: l.common_close,
                  subtitle: [
                    isAdv ? l.textStudio_modeAdventure : l.textStudio_modeStory,
                    if (tpl.sourceFormat != 'native')
                      tpl.sourceFormat.toUpperCase(),
                    if (tpl.creator.isNotEmpty) tpl.creator,
                    if (tpl.hasLegacyStatusBar) l.rpStatusPrompt,
                  ].join(' · '),
                  headerTrailing: coverFile == null
                      ? null
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(5),
                          child: Image.file(
                            coverFile,
                            width: 36,
                            height: 40,
                            fit: BoxFit.cover,
                          ),
                        ),
                  body: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    spacing: 14,
                    children: [
                      if (tpl.description.trim().isNotEmpty &&
                          tpl.description != tpl.title)
                        Text(
                          tpl.description,
                          style: UiText.sans(13, color: c.muted, height: 1.6),
                        ),
                      if (pi && widget.data.personas.any((p) => !p.isEntity))
                        Row(
                          spacing: 10,
                          children: [
                            Text(
                              l.rpHero,
                              style: UiText.sans(12, color: c.muted),
                            ),
                            Expanded(
                              child: StudioSelect<String>(
                                compact: true,
                                value: selectedPersonaId ?? '',
                                placeholder: l.rpNobody,
                                options: [
                                  StudioSelectOption<String>(
                                    value: '',
                                    label: l.rpNobody,
                                  ),
                                  for (final p in widget.data.personas.where(
                                    (e) => !e.isEntity,
                                  ))
                                    StudioSelectOption<String>(
                                      value: p.id,
                                      label: p.name,
                                    ),
                                ],
                                onChanged: (v) => setDialogState(
                                  () =>
                                      selectedPersonaId = v.isEmpty ? null : v,
                                ),
                              ),
                            ),
                          ],
                        ),
                      if (openings.length > 1)
                        Row(
                          key: const Key('scenario-opening-pager'),
                          children: [
                            Expanded(
                              child: Text(
                                l.rpOpenerCount(openings.length),
                                style: UiText.sans(12, color: c.muted),
                              ),
                            ),
                            UiIconBox(
                              glyph: UiGlyphs.chevronLeft,
                              onTap: () => setDialogState(
                                () => openingIdx =
                                    (openingIdx - 1) % openings.length,
                              ),
                            ),
                            Text(
                              '${openingIdx + 1} / ${openings.length}',
                              style: UiText.mono(12, color: c.ink),
                            ),
                            UiIconBox(
                              key: const Key('opening-next'),
                              glyph: UiGlyphs.chevronRight,
                              onTap: () => setDialogState(
                                () => openingIdx =
                                    (openingIdx + 1) % openings.length,
                              ),
                            ),
                          ],
                        ),
                      if (currentOpening.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.all(15),
                          decoration: BoxDecoration(
                            color: c.bg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            currentOpening,
                            style: UiText.sans(14, color: c.ink, height: 1.75),
                          ),
                        ),
                      for (final (title, value) in [
                        (l.textStudio_boardNotesBackground, tpl.memory),
                        (l.textStudio_boardNotesDirector, tpl.authorsNote),
                        (l.textStudio_tabBoard, tpl.boardBlueprint),
                      ])
                        if (value.trim().isNotEmpty)
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 5,
                            children: [
                              Text(
                                title,
                                style: UiText.sans(11, color: c.faint),
                              ),
                              Text(
                                expander.expand(value.trim()),
                                style: UiText.sans(
                                  12,
                                  color: c.muted,
                                  height: 1.6,
                                ),
                              ),
                            ],
                          ),
                      if (tpl.supportsThirdParty && !hasThirdParty)
                        Text(
                          l.textStudio_noThirdPartyModelsHint,
                          style: UiText.sans(12, color: c.muted),
                        ),
                    ],
                  ),
                  actions: [
                    if (tpl.supportsOfficialNai)
                      UiBtn(
                        tone: preferPi ? UiBtnTone.normal : UiBtnTone.solid,
                        onTap: () => launch(TextStoryEngine.officialNai),
                        children: [Text(l.textStudio_scenarioLaunchNai)],
                      ),
                    if (pi)
                      UiBtn(
                        tone: preferPi ? UiBtnTone.solid : UiBtnTone.normal,
                        onTap: () => launch(TextStoryEngine.thirdParty),
                        children: [Text(l.textStudio_scenarioLaunchPi)],
                      ),
                  ],
                );
              },
            ),
          ),
    );
    if (mounted && chosen != null) {
      if (widget.actions.onStartScenario != null) {
        widget.actions.onStartScenario!(
          tpl,
          engine: chosen.engine,
          personaId: chosen.personaId ?? '',
          openingIndex: chosen.openingIndex,
        );
      } else {
        widget.actions.onCreateFromScenario(tpl, engine: chosen.engine);
      }
    }
  }

  Future<void> _saveSessionPreset(
    TextStory story,
    Iterable<String> reserved, [
    TextSamplingPreset? editing,
  ]) async {
    final l = context.l10n;
    var name = editing?.name ?? '', description = editing?.description ?? '';
    final save = await _runWithModalGuard(
      () => showStudioDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, refresh) {
            final duplicate =
                reserved.contains(name.trim()) && name.trim() != editing?.name;
            return StudioDialogFrame(
              title: editing == null ? l.rpSaveCopy : l.rpUpdatePreset,
              subtitle: l.rpUseCurrent,
              closeTooltip: l.common_close,
              body: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  Text(
                    l.textStudio_presetNameLabel,
                    style: UiText.sans(12, color: ctx.ui.muted),
                  ),
                  UiTextInput(
                    key: const Key('preset-name'),
                    value: name,
                    autofocus: true,
                    hint: l.textStudio_presetNameHint,
                    onChanged: (v) => refresh(() => name = v),
                  ),
                  if (duplicate)
                    Text(
                      l.refs_dupExists,
                      style: UiText.sans(12, color: ctx.ui.error),
                    ),
                  Text(
                    l.textStudio_presetDescLabel,
                    style: UiText.sans(12, color: ctx.ui.muted),
                  ),
                  UiTextInput(
                    value: description,
                    hint: l.textStudio_presetDescHint,
                    onChanged: (v) => description = v,
                  ),
                ],
              ),
              actions: [
                StudioDialogBtn(
                  label: l.common_cancel,
                  onPressed: () => Navigator.pop(ctx, false),
                ),
                StudioDialogBtn(
                  key: const Key('save-session-preset'),
                  tone: StudioDialogBtnTone.primary,
                  label: l.common_save,
                  onPressed: name.trim().isEmpty || duplicate
                      ? null
                      : () => Navigator.pop(ctx, true),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (save != true || !mounted) return;
    widget.actions.onSaveCustomPreset?.call(
      id: editing?.id,
      name: name.trim(),
      description: description.trim(),
      params: story.params,
      engine: story.engine,
    );
  }

  Widget _presetChooser(TextStory story) {
    final l = context.l10n, c = context.ui, a = widget.actions;
    final pi = story.isThirdPartyEngine;
    final presets =
        <
          ({
            String title,
            TextGenerationParams params,
            TextSamplingPreset? custom,
          })
        >[
          (
            title: l.textStudio_presetDefault,
            params: TextGenerationParams.defaultPreset,
            custom: null,
          ),
          if (pi) ...[
            (
              title: l.textStudio_presetPiBalancedTitle,
              params: TextGenerationParams.piBalanced,
              custom: null,
            ),
            (
              title: l.textStudio_presetPiDeepRpTitle,
              params: TextGenerationParams.piDeepRp,
              custom: null,
            ),
          ] else ...[
            (
              title: l.textStudio_presetCreative,
              params: TextGenerationParams.creative,
              custom: null,
            ),
            (
              title: l.textStudio_presetStrictGm,
              params: TextGenerationParams.strictGm,
              custom: null,
            ),
          ],
          for (final p in widget.data.customPresets)
            if (p.engine == story.engine)
              (title: p.name, params: p.params, custom: p),
        ];
    final current = presets
        .where((p) => p.params.presetId == story.params.presetId)
        .firstOrNull;
    final custom = current?.custom;
    final adjusted =
        current != null &&
        !const DeepCollectionEquality().equals(
          story.params.toJson(),
          story.params
              .applyPresetForEngine(story.engine, current.params)
              .toJson(),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l.rpLocalPreset,
                style: UiText.sans(13, weight: FontWeight.w600, color: c.ink),
              ),
            ),
            Text(pi ? 'Pi' : 'NAI', style: UiText.sans(11, color: c.muted)),
          ],
        ),
        UiAnchoredMenu(
          key: const Key('session-presets'),
          matchTriggerWidth: true,
          trigger: (open) => UiBtn(
            expand: true,
            onTap: open,
            children: [
              Expanded(
                child: Text(
                  current?.title ?? l.textStudio_customBadge,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (adjusted)
                Text(l.rpAdjusted, style: UiText.sans(11, color: c.muted)),
              const UiGlyph(UiGlyphs.chevronDown),
            ],
          ),
          items: [
            for (final p in presets)
              UiMenuItem(
                key: Key('preset-card-${p.params.presetId}'),
                label: p.title,
                checked: p == current && !adjusted,
                subtitle: p.custom?.description.isNotEmpty == true
                    ? p.custom!.description
                    : null,
                onTap: () {
                  if (a.onApplyPresetForEngine != null) {
                    a.onApplyPresetForEngine!(story.engine, p.params);
                  } else {
                    a.onUpdateParams(
                      story.params.applyPresetForEngine(story.engine, p.params),
                    );
                  }
                },
              ),
            if (a.onSaveCustomPreset != null) ...[
              UiMenuItem(
                divider: true,
                label: l.rpSaveCopy,
                glyph: UiGlyphs.copy,
                onTap: () =>
                    _saveSessionPreset(story, presets.map((e) => e.title)),
              ),
              if (custom != null)
                UiMenuItem(
                  label: l.rpUpdatePreset,
                  glyph: UiGlyphs.pencil,
                  onTap: () => _saveSessionPreset(
                    story,
                    presets.map((e) => e.title),
                    custom,
                  ),
                ),
            ],
            if (pi && a.onImportSillyTavernPreset != null)
              UiMenuItem(
                label: l.rpStPreset,
                glyph: UiGlyphs.download,
                onTap: a.onImportSillyTavernPreset!,
              ),
            if (custom != null && a.onDeleteCustomPreset != null)
              UiMenuItem(
                label: l.common_delete,
                glyph: UiGlyphs.trash,
                divider: true,
                danger: true,
                onTap: () async {
                  if (await confirmStudioRemoval(context, custom.name) &&
                      mounted) {
                    a.onDeleteCustomPreset!(custom.id);
                  }
                },
              ),
          ],
        ),
      ],
    );
  }
}
