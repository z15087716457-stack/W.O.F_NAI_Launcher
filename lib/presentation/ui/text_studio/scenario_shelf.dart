part of 'text_studio_view.dart';

/// Templates and engine settings share the same library header and search state.
extension _ScenarioShelf on _TextStudioViewState {
  Widget _buildPresetsScenariosView(BuildContext context, StateSetter update) {
    final c = context.ui;
    final l = context.l10n;
    final activeStory = widget.data.activeStory;
    final activeEngine = activeStory?.engine ?? TextStoryEngine.officialNai;
    final activePresetId =
        activeStory?.params.presetId ??
        (activeEngine == TextStoryEngine.thirdParty
            ? 'pi_balanced'
            : 'default');
    final scenarios = widget.data.scenarios;
    final customPresets = widget.data.customPresets;
    final hasThirdParty = widget.data.availableModels.any(
      (m) => !m.isOfficialNai,
    );
    final presetEngineTab = _presetEngineTab ?? activeEngine;
    final canApplyPreset =
        activeStory == null || activeStory.engine == presetEngineTab;
    final totalPresetsCount =
        3 +
        2 +
        customPresets.length; // 3 NAI built-ins + 2 Pi built-ins + custom

    final query = _scenarioSearch.trim().toLowerCase();
    final filteredScenarios = scenarios.where((tpl) {
      if (_scenarioEngineFilter != null &&
          !tpl.supportedEngines.contains(_scenarioEngineFilter)) {
        return false;
      }
      if (query.isEmpty) return true;
      return tpl.title.toLowerCase().contains(query) ||
          tpl.description.toLowerCase().contains(query) ||
          tpl.genre.toLowerCase().contains(query) ||
          tpl.tags.toLowerCase().contains(query);
    }).toList();

    String formatNaiStats(TextGenerationParams p) => p.isDefaultPreset
        ? '${l.textStudio_presetDefaultStats} · ${p.maxTokens} tok'
        : 'T ${p.temperature.toStringAsFixed(2)} · P ${p.topP.toStringAsFixed(2)} · ${p.maxTokens} tok';

    String formatPiStats(TextGenerationParams p) {
      final enabledMods = p.promptModules.where((m) => m.enabled).length;
      final parts = <String>[
        if (p.promptModules.isNotEmpty)
          l.rpModuleCount('$enabledMods/${p.promptModules.length}'),
        p.keepThinkingHistory
            ? l.textStudio_presetPiThinkingOn
            : l.textStudio_presetPiThinkingOff,
        p.autoCompact
            ? l.textStudio_presetPiCompactOn(
                (p.autoCompactThreshold * 100).round(),
              )
            : l.textStudio_presetPiCompactOff,
        p.reasoningEffort.isEmpty || p.reasoningEffort == 'auto'
            ? l.textStudio_reasoningAuto
            : p.reasoningEffort,
        if (p.systemPromptPrefix.trim().isNotEmpty)
          l.textStudio_presetHasPrefixTag,
      ];
      return parts.join(' · ');
    }

    void applyPreset(TextStoryEngine eng, TextGenerationParams p) {
      if (!canApplyPreset) return;
      if (widget.actions.onApplyPresetForEngine != null) {
        widget.actions.onApplyPresetForEngine!(eng, p);
      } else {
        widget.actions.onUpdateParams(p);
      }
    }

    final naiCustomPresets = customPresets
        .where((p) => p.engine == TextStoryEngine.officialNai)
        .toList();
    final piCustomPresets = customPresets
        .where((p) => p.engine == TextStoryEngine.thirdParty)
        .toList();

    final presetCards = presetEngineTab == TextStoryEngine.thirdParty
        ? <Widget>[
            _PresetOverviewCard(
              key: const Key('preset-card-pi_balanced'),
              presetId: 'pi_balanced',
              title: l.textStudio_presetPiBalancedTitle,
              badge: l.textStudio_presetBuiltInBadge,
              description: l.textStudio_presetPiBalancedDesc,
              selected: canApplyPreset && activePresetId == 'pi_balanced',
              canApply: canApplyPreset,
              stats: formatPiStats(TextGenerationParams.piBalanced),
              onApply: () => applyPreset(
                TextStoryEngine.thirdParty,
                TextGenerationParams.piBalanced,
              ),
              onConfigureModules: widget.actions.onSaveCustomPreset == null
                  ? null
                  : () => _openPresetModulesEditor(
                      title: l.textStudio_presetPiBalancedTitle,
                      baseParams: TextGenerationParams.piBalanced,
                    ),
            ),
            _PresetOverviewCard(
              key: const Key('preset-card-pi_deep_rp'),
              presetId: 'pi_deep_rp',
              title: l.textStudio_presetPiDeepRpTitle,
              badge: l.textStudio_presetBuiltInBadge,
              description: l.textStudio_presetPiDeepRpDesc,
              selected: canApplyPreset && activePresetId == 'pi_deep_rp',
              canApply: canApplyPreset,
              stats: formatPiStats(TextGenerationParams.piDeepRp),
              onApply: () => applyPreset(
                TextStoryEngine.thirdParty,
                TextGenerationParams.piDeepRp,
              ),
              onConfigureModules: widget.actions.onSaveCustomPreset == null
                  ? null
                  : () => _openPresetModulesEditor(
                      title: l.textStudio_presetPiDeepRpTitle,
                      baseParams: TextGenerationParams.piDeepRp,
                    ),
            ),
            for (final preset in piCustomPresets)
              _PresetOverviewCard(
                key: Key('preset-card-${preset.id}'),
                presetId: preset.id,
                title: preset.name,
                badge: l.textStudio_customBadge,
                description: preset.description.isNotEmpty
                    ? preset.description
                    : l.textStudio_presetCustomFallbackDesc,
                selected: canApplyPreset && activePresetId == preset.id,
                canApply: canApplyPreset,
                stats: formatPiStats(preset.params),
                onApply: () =>
                    applyPreset(TextStoryEngine.thirdParty, preset.params),
                onConfigureModules: widget.actions.onSaveCustomPreset == null
                    ? null
                    : () => _openPresetModulesEditor(
                        title: preset.name,
                        baseParams: preset.params,
                        editingCustomPreset: preset,
                      ),
                onEdit: widget.actions.onSaveCustomPreset == null
                    ? null
                    : () => _openPresetDialog(
                        editing: preset,
                        engine: TextStoryEngine.thirdParty,
                      ),
                onDelete: widget.actions.onDeleteCustomPreset == null
                    ? null
                    : () => widget.actions.onDeleteCustomPreset!(preset.id),
              ),
          ]
        : <Widget>[
            _PresetOverviewCard(
              key: const Key('preset-card-default'),
              presetId: 'default',
              title: l.textStudio_presetDefault,
              badge: l.textStudio_presetDefaultBadge,
              description: l.textStudio_presetDefaultDesc,
              selected: canApplyPreset && activePresetId == 'default',
              canApply: canApplyPreset,
              stats: formatNaiStats(TextGenerationParams.defaultPreset),
              onApply: () => applyPreset(
                TextStoryEngine.officialNai,
                TextGenerationParams.defaultPreset,
              ),
            ),
            _PresetOverviewCard(
              key: const Key('preset-card-strict_gm'),
              presetId: 'strict_gm',
              title: l.textStudio_presetStrictGmTitle,
              badge: l.textStudio_presetAdventureBadge,
              description: l.textStudio_presetStrictGmDesc,
              selected: canApplyPreset && activePresetId == 'strict_gm',
              canApply: canApplyPreset,
              stats: formatNaiStats(TextGenerationParams.strictGm),
              onApply: () => applyPreset(
                TextStoryEngine.officialNai,
                TextGenerationParams.strictGm,
              ),
            ),
            _PresetOverviewCard(
              key: const Key('preset-card-creative'),
              presetId: 'creative',
              title: l.textStudio_presetCreative,
              badge: l.textStudio_presetBuiltInBadge,
              description: l.textStudio_presetCreativeDesc,
              selected: canApplyPreset && activePresetId == 'creative',
              canApply: canApplyPreset,
              stats: formatNaiStats(TextGenerationParams.creative),
              onApply: () => applyPreset(
                TextStoryEngine.officialNai,
                TextGenerationParams.creative,
              ),
            ),
            for (final preset in naiCustomPresets)
              _PresetOverviewCard(
                key: Key('preset-card-${preset.id}'),
                presetId: preset.id,
                title: preset.name,
                badge: l.textStudio_customBadge,
                description: preset.description.isNotEmpty
                    ? preset.description
                    : l.textStudio_presetCustomFallbackDesc,
                selected: canApplyPreset && activePresetId == preset.id,
                canApply: canApplyPreset,
                stats: formatNaiStats(preset.params),
                onApply: () =>
                    applyPreset(TextStoryEngine.officialNai, preset.params),
                onEdit: widget.actions.onSaveCustomPreset == null
                    ? null
                    : () => _openPresetDialog(
                        editing: preset,
                        engine: TextStoryEngine.officialNai,
                      ),
                onDelete: widget.actions.onDeleteCustomPreset == null
                    ? null
                    : () => widget.actions.onDeleteCustomPreset!(preset.id),
              ),
          ];

    final scenariosTab = _presetsPageTab == 0;
    final tools = [
      if (scenariosTab && widget.actions.onImportSillyTavernCard != null)
        UiBtn(
          key: const Key('text-studio-import-st-card-btn'),
          tone: UiBtnTone.ghost,
          onTap: widget.actions.onImportSillyTavernCard,
          children: [
            const UiGlyph(UiGlyphs.upload, size: 14),
            Text(l.rpStCard),
          ],
        ),
      if (!scenariosTab &&
          presetEngineTab == TextStoryEngine.thirdParty &&
          widget.actions.onImportSillyTavernPreset != null)
        UiBtn(
          key: const Key('text-studio-import-st-preset-btn'),
          tone: UiBtnTone.ghost,
          onTap: widget.actions.onImportSillyTavernPreset,
          children: [
            const UiGlyph(UiGlyphs.upload, size: 14),
            Text(l.rpStPreset),
          ],
        ),
      if (scenariosTab && widget.actions.onSaveCustomScenario != null)
        UiBtn(
          key: const Key('text-studio-new-scenario-btn'),
          tone: UiBtnTone.solid,
          onTap: () => _openScenarioDialog(),
          children: [
            const UiGlyph(UiGlyphs.plus, size: 14),
            Text(l.textStudio_newScenarioBtn),
          ],
        ),
      if (!scenariosTab && widget.actions.onSaveCustomPreset != null)
        UiBtn(
          key: const Key('text-studio-new-preset-btn'),
          tone: UiBtnTone.solid,
          onTap: () => _openPresetDialog(engine: presetEngineTab),
          children: [
            const UiGlyph(UiGlyphs.plus, size: 14),
            Text(l.textStudio_newPresetBtn),
          ],
        ),
      if (widget.actions.onToggleAgent != null)
        AgentToggleButton(
          expanded: widget.data.agentOpen,
          badge: widget.data.agentBadge,
          tooltip: l.textStudio_agentToggleTooltip,
          onPressed: widget.actions.onToggleAgent!,
        ),
    ];
    Widget category(TextStoryEngine? engine, String label) => UiFilterChip(
      key: Key('scenario-filter-${engine?.name ?? "all"}'),
      label: label,
      selected: _scenarioEngineFilter == engine,
      onTap: () => update(() => _scenarioEngineFilter = engine),
    );
    Widget tab(int i, String title, int count) {
      final active = i == _presetsPageTab;
      return Semantics(
        button: true,
        selected: active,
        child: UiPressable(
          key: Key(
            'text-studio-presets-tab-${i == 0 ? "scenarios" : "presets"}',
          ),
          onTap: () => update(() => _presetsPageTab = i),
          builder: (_, hover) => Container(
            padding: const EdgeInsets.only(top: 4, bottom: 10),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  width: 2,
                  color: active ? c.ink : Colors.transparent,
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Text(
                  title,
                  style: UiText.sans(
                    13,
                    weight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active || hover ? c.ink : c.muted,
                  ),
                ),
                Text('$count', style: UiText.mono(11, color: c.muted)),
              ],
            ),
          ),
        ),
      );
    }

    final engineSwitch = UiSegmented<TextStoryEngine>(
      key: const Key('text-studio-presets-engine-switch'),
      values: const [TextStoryEngine.thirdParty, TextStoryEngine.officialNai],
      selected: presetEngineTab,
      height: 30,
      itemPadding: 10,
      labelOf: (e) => e == TextStoryEngine.thirdParty
          ? l.textStudio_engineThirdParty
          : l.textStudio_engineOfficial,
      onChanged: (e) => update(() => _presetEngineTab = e),
    );
    return ColoredBox(
      key: const Key('text-studio-presets-page'),
      color: c.page,
      child: CallbackShortcuts(
        bindings: {
          if (scenariosTab)
            const SingleActivator(LogicalKeyboardKey.slash):
                _scenarioFocus.requestFocus,
        },
        child: Focus(
          autofocus: true,
          skipTraversal: true,
          child: LayoutBuilder(
            builder: (context, box) {
              final compact = box.maxWidth < 640;
              final padding = compact ? 18.0 : 28.0;
              final title = Text(
                l.textStudio_presetsPageTitle,
                style: literaryType(23, c.ink),
              );
              final actions = Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: tools,
              );
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(padding, 18, padding, 44),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 18,
                      children: [
                        WindowHeaderDragSurface(
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 16,
                            runSpacing: 12,
                            children: [title, actions],
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border(bottom: BorderSide(color: c.line)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    spacing: 24,
                                    children: [
                                      tab(
                                        0,
                                        l.textStudio_scenariosTitle,
                                        scenarios.length,
                                      ),
                                      tab(
                                        1,
                                        l.textStudio_presetsTabEnginePresets,
                                        totalPresetsCount,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (!scenariosTab && !compact)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 7),
                                  child: engineSwitch,
                                ),
                            ],
                          ),
                        ),
                        if (scenariosTab) ...[
                          Wrap(
                            spacing: 12,
                            runSpacing: 10,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  category(
                                    null,
                                    l.textStudio_scenarioFilterAll,
                                  ),
                                  category(
                                    TextStoryEngine.thirdParty,
                                    l.textStudio_engineThirdParty,
                                  ),
                                  category(
                                    TextStoryEngine.officialNai,
                                    l.textStudio_engineOfficial,
                                  ),
                                ],
                              ),
                              SizedBox(
                                width: compact ? double.infinity : 248,
                                child: UiSearchField(
                                  showSlashHint: true,
                                  key: const Key('scenario-search-input'),
                                  value: _scenarioSearch,
                                  focusNode: _scenarioFocus,
                                  hint: l.textStudio_scenarioSearchHint,
                                  height: 32,
                                  debounce: Duration.zero,
                                  onChanged: (v) =>
                                      update(() => _scenarioSearch = v),
                                ),
                              ),
                            ],
                          ),
                          if (filteredScenarios.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 48),
                              child: Column(
                                spacing: 14,
                                children: [
                                  UiGlyph(
                                    UiGlyphs.book,
                                    size: 30,
                                    color: c.faint,
                                  ),
                                  Text(
                                    scenarios.isEmpty
                                        ? l.textStudio_scenariosEmpty
                                        : l.textStudio_scenarioNoMatches,
                                    style: UiText.sans(13, color: c.muted),
                                  ),
                                  if (scenarios.isEmpty &&
                                      widget
                                              .actions
                                              .onRestoreDefaultScenarios !=
                                          null)
                                    UiBtn(
                                      key: const Key(
                                        'text-studio-restore-default-scenarios-btn',
                                      ),
                                      onTap: widget
                                          .actions
                                          .onRestoreDefaultScenarios,
                                      children: [
                                        const UiGlyph(
                                          UiGlyphs.refresh,
                                          size: 14,
                                        ),
                                        Text(
                                          l.textStudio_restoreDefaultScenarios,
                                        ),
                                      ],
                                    ),
                                ],
                              ),
                            )
                          else
                            Column(
                              children: [
                                for (final (i, tpl)
                                    in filteredScenarios.indexed) ...[
                                  if (i != 0)
                                    ColoredBox(
                                      color: c.line,
                                      child: const SizedBox(
                                        height: 1,
                                        width: double.infinity,
                                      ),
                                    ),
                                  _scenarioTile(
                                    context,
                                    tpl,
                                    preferred:
                                        _scenarioEngineFilter ?? activeEngine,
                                    hasThirdParty: hasThirdParty,
                                    compact: compact,
                                  ),
                                ],
                              ],
                            ),
                        ] else ...[
                          if (compact)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: engineSwitch,
                              ),
                            ),
                          Column(
                            key: const Key(
                              'text-studio-presets-sampling-section',
                            ),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 10,
                            children: [
                              Text(
                                !canApplyPreset
                                    ? l.textStudio_presetCrossEngineGuard
                                    : presetEngineTab ==
                                          TextStoryEngine.thirdParty
                                    ? l.textStudio_presetPiSectionDesc
                                    : '${l.textStudio_samplingPresets} · ${l.textStudio_presetNaiSectionDesc}',
                                style: UiText.sans(
                                  12,
                                  color: canApplyPreset ? c.muted : c.goldInk,
                                  height: 1.6,
                                ),
                              ),
                              ...presetCards,
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _scenarioTile(
    BuildContext context,
    TextScenarioTemplate tpl, {
    required TextStoryEngine preferred,
    required bool hasThirdParty,
    required bool compact,
  }) {
    final l = context.l10n, c = context.ui, actions = widget.actions;
    final mode = tpl.mode == TextStoryMode.adventure
        ? l.textStudio_modeAdventure
        : l.textStudio_modeStory;
    final meta = [
      mode,
      if (tpl.genre.trim().isNotEmpty) tpl.genre.trim(),
      if (tpl.sourceFormat != 'native') tpl.sourceFormat.toUpperCase(),
      if (tpl.allOpenings.length > 1) l.rpOpenerCount(tpl.allOpenings.length),
      if (tpl.hasLegacyStatusBar) l.rpStatusPrompt,
      if (tpl.boardBlueprint.trim().isNotEmpty)
        l.textStudio_scenarioBoardBlueprintTag,
    ];
    final engines = [
      for (final e in [
        preferred,
        ...TextStoryEngine.values.where((e) => e != preferred),
      ])
        if (tpl.supportedEngines.contains(e) &&
            (hasThirdParty || e == TextStoryEngine.officialNai))
          e,
    ];
    String launchLabel(TextStoryEngine e) => e == TextStoryEngine.thirdParty
        ? l.textStudio_scenarioLaunchPi
        : l.textStudio_scenarioLaunchNai;
    void preview() =>
        _openScenarioPreviewDialog(tpl, hasThirdParty: hasThirdParty);
    void launch(TextStoryEngine e) =>
        actions.onCreateFromScenario(tpl, engine: e);
    final controls = Wrap(
      spacing: 2,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        UiIconBox(
          key: Key('scenario-preview-${tpl.id}'),
          glyph: UiGlyphs.eye,
          onTap: preview,
          tooltip: l.textStudio_scenarioPreviewTooltip,
        ),
        if (actions.onSaveCustomScenario != null)
          UiIconBox(
            key: Key('scenario-edit-${tpl.id}'),
            glyph: UiGlyphs.pencil,
            onTap: () => _openScenarioDialog(editing: tpl),
            tooltip: l.textStudio_editScenarioTitle,
          ),
        if (actions.onDeleteCustomScenario != null)
          UiIconBox(
            key: Key('scenario-delete-${tpl.id}'),
            glyph: UiGlyphs.trash,
            onTap: () => actions.onDeleteCustomScenario!(tpl.id),
            tooltip: l.common_delete,
          ),
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: engines.isEmpty
              ? Text(l.rpNeedModel, style: UiText.sans(12, color: c.muted))
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 2,
                  children: [
                    UiBtn(
                      key: Key(
                        'scenario-launch-${tpl.id}-${engines.first.name}',
                      ),
                      onTap: () => launch(engines.first),
                      children: [
                        const UiGlyph(UiGlyphs.play, size: 13),
                        Text(launchLabel(engines.first)),
                      ],
                    ),
                    if (engines.length > 1)
                      UiAnchoredMenu(
                        right: true,
                        trigger: (open) => UiIconBox(
                          key: Key('scenario-engines-${tpl.id}'),
                          glyph: UiGlyphs.chevronDown,
                          tooltip: l.textStudio_engineLabel,
                          onTap: open,
                          size: 26,
                          glyphSize: 13,
                        ),
                        items: [
                          for (final eng in engines)
                            UiMenuItem(
                              key: Key(
                                'scenario-alternate-${tpl.id}-${eng.name}',
                              ),
                              label: launchLabel(eng),
                              leading: TextStoryEngineBadge(
                                engine: eng,
                                forcePiIcon: true,
                                size: 13,
                                color: c.ink,
                              ),
                              onTap: () => launch(eng),
                            ),
                        ],
                      ),
                  ],
                ),
        ),
      ],
    );
    Widget jacket() => printImage(switch (tpl.id) {
      'tpl_cyber_clinic' => 9,
      'tpl_snow_fortress' => 8,
      'tpl_blank_story' => 7,
      _ => tpl.id.codeUnits.fold(0, (a, b) => a + b) % 12,
    }, width: 194);
    final cover = tpl.coverPath;
    final details = UiPressable(
      onTap: preview,
      builder: (_, hover) => Row(
        spacing: compact ? 12 : 18,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: SizedBox(
              width: compact ? 60 : 83,
              height: compact ? 80 : 104,
              child: cover == null || cover.isEmpty
                  ? jacket()
                  : Image.file(
                      File(cover),
                      cacheWidth: 194,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => jacket(),
                    ),
            ),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text(
                  tpl.title,
                  maxLines: compact ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: literaryType(
                    compact ? 16 : 18,
                    hover ? c.goldInk : c.ink,
                  ),
                ),
                Text(
                  meta.join('  ·  '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(11.5, color: c.muted, height: 1.4),
                ),
                if (tpl.description.trim().isNotEmpty)
                  Text(
                    tpl.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(12.5, color: c.muted, height: 1.55),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return Padding(
      key: Key('scenario-card-${tpl.id}'),
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: compact
          ? Column(
              spacing: 9,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [details, controls],
            )
          : Row(
              spacing: 12,
              children: [
                Expanded(child: details),
                controls,
              ],
            ),
    );
  }
}

class _PresetOverviewCard extends StatelessWidget {
  const _PresetOverviewCard({
    super.key,
    required this.presetId,
    required this.title,
    required this.badge,
    required this.description,
    required this.selected,
    required this.canApply,
    required this.stats,
    required this.onApply,
    this.onConfigureModules,
    this.onEdit,
    this.onDelete,
  });

  final String presetId;
  final String title;
  final String badge;
  final String description;
  final bool selected;
  final bool canApply;
  final String stats;
  final VoidCallback onApply;
  final VoidCallback? onConfigureModules;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final controls = Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (onConfigureModules != null)
          UiIconBox(
            glyph: UiGlyphs.grid,
            tooltip: l.rpPresetModules,
            onTap: onConfigureModules,
          ),
        if (onEdit != null)
          UiIconBox(
            glyph: UiGlyphs.pencil,
            tooltip: l.textStudio_editPresetTitle,
            onTap: onEdit,
          ),
        if (onDelete != null)
          UiIconBox(
            glyph: UiGlyphs.trash,
            tooltip: l.common_delete,
            onTap: onDelete,
          ),
        if (canApply)
          UiBtn(
            key: Key('preset-apply-$presetId'),
            tone: selected ? UiBtnTone.ghost : UiBtnTone.normal,
            color: selected ? c.goldInk : null,
            onTap: onApply,
            children: [
              if (selected) const UiGlyph(UiGlyphs.check, size: 14),
              Text(
                selected
                    ? l.textStudio_presetAppliedBtn
                    : l.textStudio_presetApplyBtn,
              ),
            ],
          )
        else
          Tooltip(
            key: Key('preset-guard-$presetId'),
            message: l.textStudio_presetCrossEngineGuard,
            child: UiGlyph(UiGlyphs.lock, size: 14, color: c.faint),
          ),
      ],
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              title,
              style: UiText.sans(14.5, weight: FontWeight.w600, color: c.ink),
            ),
            if (badge != title)
              Text(badge, style: UiText.sans(11.5, color: c.muted)),
          ],
        ),
        Text(
          description,
          style: UiText.sans(12.5, color: c.muted, height: 1.55),
        ),
        Text(
          stats,
          style: UiText.mono(
            11.5,
            color: selected ? c.goldInk : c.muted,
            height: 1.45,
          ),
        ),
      ],
    );
    return UiPressable(
      onTap: canApply ? onApply : null,
      builder: (_, hover) => Container(
        decoration: BoxDecoration(
          color: selected
              ? c.amber.withValues(alpha: .055)
              : hover
              ? c.hover
              : c.card,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? c.amber.withValues(alpha: .34) : c.line,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        child: LayoutBuilder(
          builder: (_, box) => box.maxWidth < 505
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    info,
                    Align(alignment: Alignment.centerRight, child: controls),
                  ],
                )
              : Row(
                  spacing: 16,
                  children: [
                    Expanded(child: info),
                    controls,
                  ],
                ),
        ),
      ),
    );
  }
}
