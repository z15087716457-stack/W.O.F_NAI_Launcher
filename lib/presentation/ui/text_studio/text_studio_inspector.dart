part of 'text_studio_widgets.dart';

/// 右侧设定与状态抽屉（320px，3 页签：状态与记忆 / 世界书 / 参数）。
class TextStudioInspector extends StatefulWidget {
  const TextStudioInspector({
    super.key,
    required this.data,
    required this.actions,
    this.width = TextReadingPrefs.defaultRightInspectorWidth,
    this.initialTab = 0,
    this.highlightedLoreId,
    this.topChromeHeight = 0,
    this.sceneViewportBuilder,
    this.activeSceneId,
    this.scenePoppedOut = false,
    this.scenePaused = false,
    this.hiddenForModal = false,
    this.onSelectScene,
    this.onToggleScenePopout,
    this.onToggleScenePaused,
    this.onFillComposer,
    this.onModalOverlayChanged,
  });

  final TextStudioViewData data;
  final TextStudioActions actions;
  final double width;
  final int initialTab;
  final String? highlightedLoreId;
  final double topChromeHeight;
  final TextSceneViewportBuilder? sceneViewportBuilder;
  final String? activeSceneId;
  final bool scenePoppedOut;
  final bool scenePaused;
  final bool hiddenForModal;
  final ValueChanged<String>? onSelectScene;
  final ValueChanged<bool>? onToggleScenePopout;
  final VoidCallback? onToggleScenePaused;
  final void Function(String text, TextComposerMode mode)? onFillComposer;
  final ValueChanged<bool>? onModalOverlayChanged;

  @override
  State<TextStudioInspector> createState() => _TextStudioInspectorState();
}

class _TextStudioInspectorState extends State<TextStudioInspector> {
  late int _tab = widget.initialTab;
  String? _expandedLoreId;
  String? _loreCategoryFilter;
  var _loreOnlyTriggered = false;
  var _loreGroupedView = true;
  final Set<String> _collapsedLoreGroups = {};
  var _advancedExpanded = false;
  var _boardNotesExpanded = false;
  var _loreEngineExpanded = false;
  var _sharedGroupsExpanded = false;
  var _regexExpanded = false;
  var _macrosExpanded = false;
  final _loreFilter = TextEditingController();
  final _memoryCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _genreCtrl = TextEditingController();
  final _tagsCtrl = TextEditingController();
  final _stopCtrl = TextEditingController();
  final _sysCtrl = TextEditingController();
  final _prefixCtrl = TextEditingController();
  String? _syncedStoryId;

  @override
  void initState() {
    super.initState();
    _expandedLoreId = widget.highlightedLoreId;
    _syncControllers();
  }

  void _syncIfDifferent(TextEditingController ctrl, String next) {
    if (ctrl.text != next) {
      ctrl.text = next;
    }
  }

  @override
  void didUpdateWidget(covariant TextStudioInspector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlightedLoreId != null &&
        widget.highlightedLoreId != oldWidget.highlightedLoreId) {
      _expandedLoreId = widget.highlightedLoreId;
      _tab = 1;
    }
    final nextStory = widget.data.activeStory;
    final prevStory = oldWidget.data.activeStory;
    if (nextStory?.id != _syncedStoryId) {
      _syncControllers();
    } else if (nextStory != null && prevStory != null) {
      if (nextStory.memory != prevStory.memory) {
        _syncIfDifferent(_memoryCtrl, nextStory.memory);
      }
      if (nextStory.authorsNote != prevStory.authorsNote) {
        _syncIfDifferent(_noteCtrl, nextStory.authorsNote);
      }
      if (nextStory.genre != prevStory.genre) {
        _syncIfDifferent(_genreCtrl, nextStory.genre);
      }
      if (nextStory.tags != prevStory.tags) {
        _syncIfDifferent(_tagsCtrl, nextStory.tags);
      }
      if (nextStory.params.systemPrompt != prevStory.params.systemPrompt) {
        _syncIfDifferent(_sysCtrl, nextStory.params.systemPrompt);
      }
      if (nextStory.params.systemPromptPrefix !=
          prevStory.params.systemPromptPrefix) {
        _syncIfDifferent(_prefixCtrl, nextStory.params.systemPromptPrefix);
      }
      final nextStops = nextStory.params.stopSequences.join(', ');
      final prevStops = prevStory.params.stopSequences.join(', ');
      if (nextStops != prevStops) {
        _syncIfDifferent(_stopCtrl, nextStops);
      }
    }
  }

  void _syncControllers() {
    final s = widget.data.activeStory;
    _syncedStoryId = s?.id;
    _memoryCtrl.text = s?.memory ?? '';
    _noteCtrl.text = s?.authorsNote ?? '';
    _genreCtrl.text = s?.genre ?? '';
    _tagsCtrl.text = s?.tags ?? '';
    _stopCtrl.text = s?.params.stopSequences.join(', ') ?? '';
    _sysCtrl.text = s?.params.systemPrompt ?? '';
    _prefixCtrl.text = s?.params.systemPromptPrefix ?? '';
  }

  @override
  void dispose() {
    _loreFilter.dispose();
    _memoryCtrl.dispose();
    _noteCtrl.dispose();
    _genreCtrl.dispose();
    _tagsCtrl.dispose();
    _stopCtrl.dispose();
    _sysCtrl.dispose();
    _prefixCtrl.dispose();
    super.dispose();
  }

  List<String> _effectiveCategoriesForStory(
    TextStory story,
    List<TextLorebookEntry> storyLorebooks,
  ) {
    final defined = <String>[
      ...story.lorebookCategories,
      for (final g in widget.data.lorebookGroups)
        if (story.attachedLoreGroupIds.contains(g.id)) ...g.lorebookCategories,
    ];
    return LorebookCategories.effectiveCategories(
      defined: defined,
      entries: storyLorebooks,
    );
  }

  Map<String, String> _effectiveCategoryIconsForStory(TextStory story) {
    final merged = <String, String>{};
    for (final g in widget.data.lorebookGroups) {
      if (story.attachedLoreGroupIds.contains(g.id)) {
        merged.addAll(g.lorebookCategoryIcons);
      }
    }
    merged.addAll(story.lorebookCategoryIcons);
    return merged;
  }

  Future<void> _openManageStoryLoreCategories(
    TextStory story,
    List<TextLorebookEntry> storyLorebooks,
  ) async {
    final counts = <String, int>{};
    for (final e in storyLorebooks) {
      if (e.storyId == story.id && e.category.isNotEmpty) {
        counts[e.category] = (counts[e.category] ?? 0) + 1;
      }
    }
    final initialCats = LorebookCategories.effectiveCategories(
      defined: story.lorebookCategories,
      entries: storyLorebooks.where((e) => e.storyId == story.id),
    );
    widget.onModalOverlayChanged?.call(true);
    try {
      final result = await showDialog<LoreCategoriesEditResult>(
        context: context,
        builder: (_) => TextStudioLoreCategoriesDialog(
          scopeTitle: story.title,
          initialCategories: initialCats,
          initialCategoryIcons: story.lorebookCategoryIcons,
          entryCounts: counts,
        ),
      );
      if (result == null) return;
      widget.actions.onUpdateLorebookCategories?.call(
        storyId: story.id,
        categories: result.categories,
        categoryIcons: result.categoryIcons,
        renames: result.renames,
        deleted: result.deleted,
      );
      if (_loreCategoryFilter != null && _loreCategoryFilter!.isNotEmpty) {
        if (result.renames.containsKey(_loreCategoryFilter)) {
          setState(
            () => _loreCategoryFilter = result.renames[_loreCategoryFilter],
          );
        } else if (result.deleted.contains(_loreCategoryFilter) ||
            !result.categories.contains(_loreCategoryFilter)) {
          setState(() => _loreCategoryFilter = null);
        }
      }
    } finally {
      widget.onModalOverlayChanged?.call(false);
    }
  }

  Future<void> _openNewLoreDialog() async {
    final story = widget.data.activeStory;
    final storyLorebooks = story == null
        ? const <TextLorebookEntry>[]
        : widget.data.lorebooks.where((e) => e.appliesToStory(story)).toList();
    final availableCats = story == null
        ? LorebookCategories.defaultCategories
        : _effectiveCategoriesForStory(story, storyLorebooks);
    final categoryIcons = story == null
        ? const <String, String>{}
        : _effectiveCategoryIconsForStory(story);
    widget.onModalOverlayChanged?.call(true);
    try {
      final result = await showDialog<TextLorebookEntry>(
        context: context,
        builder: (_) => TextStudioLorebookEditorDialog(
          defaultStoryId: story?.id,
          availableCategories: availableCats,
          categoryIcons: categoryIcons,
          isOfficialNai: story?.isOfficialEngine == true,
        ),
      );
      if (result == null) return;
      if (widget.actions.onAddLorebookEntry != null) {
        widget.actions.onAddLorebookEntry!(result);
      } else {
        widget.actions.onAddLorebook(
          name: result.name,
          keys: result.keys,
          content: result.content,
          storyId: result.storyId,
          groupId: result.groupId,
        );
      }
    } finally {
      widget.onModalOverlayChanged?.call(false);
    }
  }

  Future<void> _openEditLoreDialog(TextLorebookEntry entry) async {
    final story = widget.data.activeStory;
    final storyLorebooks = story == null
        ? const <TextLorebookEntry>[]
        : widget.data.lorebooks.where((e) => e.appliesToStory(story)).toList();
    final availableCats = story == null
        ? LorebookCategories.defaultCategories
        : _effectiveCategoriesForStory(story, storyLorebooks);
    final categoryIcons = story == null
        ? const <String, String>{}
        : _effectiveCategoryIconsForStory(story);
    final isOfficialNai = story?.isOfficialEngine == true;
    widget.onModalOverlayChanged?.call(true);
    try {
      final result = await showDialog<TextLorebookEntry>(
        context: context,
        builder: (_) => TextStudioLorebookEditorDialog(
          initialEntry: entry,
          availableCategories: availableCats,
          categoryIcons: categoryIcons,
          isOfficialNai: isOfficialNai,
          onConvertToPersona:
              !isOfficialNai && widget.actions.onConvertLoreToPersona != null
              ? () => widget.actions.onConvertLoreToPersona!(entry.id)
              : null,
        ),
      );
      if (result != null) {
        widget.actions.onUpdateLorebook(result);
      }
    } finally {
      widget.onModalOverlayChanged?.call(false);
    }
  }

  Future<void> _openStoryPackTuneDialog(
    TextStory story,
    TextLorebookGroup group,
  ) async {
    final c = context.ui;
    final packLore = widget.data.lorebooks
        .where((e) => e.storyId == null && e.groupId == group.id)
        .toList(growable: false);
    final personaById = {for (final p in widget.data.personas) p.id: p};
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) {
          final liveStory =
              widget.data.stories.where((s) => s.id == story.id).firstOrNull ??
              story;
          final ex = liveStory.exclusionsForGroup(group.id);
          final exCount = ex.totalCount;

          Widget itemRow({
            required IconData icon,
            required String title,
            required bool excluded,
            required VoidCallback onToggle,
          }) {
            return Container(
              margin: const EdgeInsets.only(bottom: 5),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: c.control,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: c.border),
              ),
              child: Row(
                spacing: 8,
                children: [
                  Icon(icon, size: 14, color: excluded ? c.faint : c.muted),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(12, color: excluded ? c.faint : c.ink)
                          .copyWith(
                            decoration: excluded
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                    ),
                  ),
                  UiChipButton(
                    height: 24,
                    primary: excluded,
                    onPressed: () {
                      onToggle();
                      setDialog(() {});
                    },
                    children: [Text(excluded ? '恢复启用' : '本会话移除')],
                  ),
                ],
              ),
            );
          }

          return StudioDialogFrame(
            key: Key('story-pack-tune-dialog-${group.id}'),
            width: 480,
            title: group.name,
            subtitle: '在这里临时移出本会话不需要的素材或词条。改动仅作用于当前会话，设定库母包保持原样。',
            headerTrailing: exCount > 0
                ? Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE5A00D).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      '已微调 · 移除 $exCount 项',
                      style: UiText.sans(
                        10.5,
                        weight: FontWeight.w600,
                        color: const Color(0xFFF5C76B),
                      ),
                    ),
                  )
                : null,
            body: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (liveStory.isThirdPartyEngine &&
                      group.stageBackdrops.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text(
                        '场景背景 (${group.stageBackdrops.length})',
                        style: UiText.sans(
                          11,
                          weight: FontWeight.w600,
                          color: c.faint,
                        ),
                      ),
                    ),
                    for (final b in group.stageBackdrops)
                      itemRow(
                        icon: Icons.landscape_outlined,
                        title: b.name,
                        excluded: ex.backdropIds.contains(b.id),
                        onToggle: () => widget
                            .actions
                            .onToggleStoryGroupExclusion
                            ?.call(liveStory.id, group.id, backdropId: b.id),
                      ),
                    const SizedBox(height: 8),
                  ],
                  if (liveStory.isThirdPartyEngine &&
                      group.customAudioEntries.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text(
                        '配乐与音效 (${group.customAudioEntries.length})',
                        style: UiText.sans(
                          11,
                          weight: FontWeight.w600,
                          color: c.faint,
                        ),
                      ),
                    ),
                    for (final a in group.customAudioEntries)
                      itemRow(
                        icon: Icons.music_note_outlined,
                        title: a.name,
                        excluded: ex.audioIds.contains(a.id),
                        onToggle: () => widget
                            .actions
                            .onToggleStoryGroupExclusion
                            ?.call(liveStory.id, group.id, audioId: a.id),
                      ),
                    const SizedBox(height: 8),
                  ],
                  if (liveStory.isThirdPartyEngine &&
                      group.linkedPersonaIds.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text(
                        '关联角色与实体 (${group.linkedPersonaIds.length})',
                        style: UiText.sans(
                          11,
                          weight: FontWeight.w600,
                          color: c.faint,
                        ),
                      ),
                    ),
                    for (final pid in group.linkedPersonaIds)
                      if (personaById[pid] != null)
                        itemRow(
                          icon: Icons.person_outline_rounded,
                          title: personaById[pid]!.name,
                          excluded: ex.personaIds.contains(pid),
                          onToggle: () => widget
                              .actions
                              .onToggleStoryGroupExclusion
                              ?.call(liveStory.id, group.id, personaId: pid),
                        ),
                    const SizedBox(height: 8),
                  ],
                  if (packLore.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text(
                        '世界书词条 (${packLore.length})',
                        style: UiText.sans(
                          11,
                          weight: FontWeight.w600,
                          color: c.faint,
                        ),
                      ),
                    ),
                    for (final entry in packLore)
                      itemRow(
                        icon: Icons.menu_book_outlined,
                        title: entry.name,
                        excluded: ex.lorebookIds.contains(entry.id),
                        onToggle: () =>
                            widget.actions.onToggleStoryGroupExclusion?.call(
                              liveStory.id,
                              group.id,
                              lorebookId: entry.id,
                            ),
                      ),
                  ],
                ],
              ),
            ),
            footerLeading: Align(
              alignment: Alignment.centerLeft,
              child: StudioDialogBtn(
                label: '取消挂载',
                tone: StudioDialogBtnTone.danger,
                small: true,
                onPressed: () {
                  widget.actions.onToggleStoryLoreGroup?.call(
                    liveStory.id,
                    group.id,
                  );
                  Navigator.pop(ctx);
                },
              ),
            ),
            actions: [
              if (exCount > 0)
                StudioDialogBtn(
                  key: const Key('story-pack-tune-restore-btn'),
                  label: '恢复默认',
                  onPressed: () {
                    widget.actions.onResetStoryGroupExclusions?.call(
                      liveStory.id,
                      group.id,
                    );
                    setDialog(() {});
                  },
                ),
              StudioDialogBtn(
                label: '完成',
                tone: StudioDialogBtnTone.primary,
                onPressed: () => Navigator.pop(ctx),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openPersonaDialog({TextPersona? editing}) async {
    widget.onModalOverlayChanged?.call(true);
    try {
      final result = await showDialog<TextPersona>(
        context: context,
        builder: (_) => TextStudioPersonaEditorDialog(initial: editing),
      );
      if (result == null) return;
      if (editing != null) {
        widget.actions.onUpdatePersona?.call(result);
      } else {
        widget.actions.onCreatePersona?.call(
          name: result.name,
          summary: result.summary,
          description: result.description,
          povHint: result.povHint,
          isDefault: result.isDefault,
        );
      }
    } finally {
      widget.onModalOverlayChanged?.call(false);
    }
  }

  Future<void> _openPromptModulesDialog(
    TextStory story, {
    String? initialSelectedId,
  }) async {
    widget.onModalOverlayChanged?.call(true);
    try {
      final result = await showDialog<List<TextPromptModule>>(
        context: context,
        builder: (_) => TextStudioPromptModulesDialog(
          title: story.title,
          initialModules: story.params.promptModules,
          initialSelectedId: initialSelectedId,
        ),
      );
      if (result != null) {
        widget.actions.onUpdateParams(
          story.params.copyWith(promptModules: result),
        );
      }
    } finally {
      widget.onModalOverlayChanged?.call(false);
    }
  }

  Future<void> _openRegexRuleDialog({TextRegexRule? editing}) async {
    widget.onModalOverlayChanged?.call(true);
    try {
      final result = await showDialog<TextRegexRule>(
        context: context,
        builder: (_) => TextStudioRegexRuleDialog(
          initial: editing,
          activeStoryId: widget.data.activeStory?.id,
        ),
      );
      if (result != null) {
        widget.actions.onUpsertRegexRule?.call(result);
      }
    } finally {
      widget.onModalOverlayChanged?.call(false);
    }
  }

  Future<void> _openDirectorMacroDialog({TextDirectorMacro? editing}) async {
    widget.onModalOverlayChanged?.call(true);
    try {
      final result = await showDialog<TextDirectorMacro>(
        context: context,
        builder: (_) => TextStudioDirectorMacroDialog(initial: editing),
      );
      if (result != null) {
        widget.actions.onUpsertDirectorMacro?.call(result);
      }
    } finally {
      widget.onModalOverlayChanged?.call(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final story = widget.data.activeStory;
    if (story == null) return const SizedBox.shrink();
    final storyLorebooks = widget.data.lorebooks
        .where((e) => e.appliesToStory(story))
        .toList();
    final triggeredList = story.isThirdPartyEngine
        ? (widget.data.thirdPartyContextStats?.triggeredLorebooks ??
              const <TextLorebookEntry>[])
        : (widget.data.contextAssembly?.triggeredLorebooks ??
              const <TextLorebookEntry>[]);
    final triggeredIds = {for (final e in triggeredList) e.id};

    return Container(
      key: const Key('text-studio-inspector'),
      width: widget.width,
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(left: BorderSide(color: c.border)),
      ),
      child: Column(
        children: [
          if (widget.topChromeHeight > 0)
            WindowHeaderDragSurface(
              child: SizedBox(
                width: double.infinity,
                height: widget.topChromeHeight,
              ),
            ),
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.border)),
            ),
            child: _FullWidthInspectorTabs(
              selected: _tab,
              memoryLabel: story.isThirdPartyEngine
                  ? l.textStudio_tabBoard
                  : l.textStudio_tabMemory,
              loreLabel: l.textStudio_tabLorebook,
              loreCount: triggeredIds.length,
              paramsLabel: l.textStudio_tabParams,
              onSelect: (t) => setState(() => _tab = t),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: switch (_tab) {
                0 =>
                  story.isThirdPartyEngine
                      ? _buildBoardTab(c, l, story)
                      : _buildMemoryTab(c, l, story),
                1 => _buildLoreTab(
                  c,
                  l,
                  story,
                  storyLorebooks,
                  triggeredIds,
                  triggeredList,
                ),
                _ => _buildParamsTab(c, l, story),
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openBoardCardDialog({TextStoryBoardCard? editing}) async {
    widget.onModalOverlayChanged?.call(true);
    try {
      final result = await showDialog<TextStoryBoardCard>(
        context: context,
        builder: (_) => _BoardCardEditDialog(editing: editing),
      );
      if (result != null) {
        widget.actions.onUpsertBoardCard?.call(result);
      }
    } finally {
      widget.onModalOverlayChanged?.call(false);
    }
  }

  Future<void> _openSvgZoomDialog(TextStoryBoardCard card) async {
    final c = context.ui;
    final sanitized = SceneHtmlSanitizer.sanitizeBoardSvg(
      card.svg,
      themeVars: buildStudioThemeCssVars(c),
    );
    if (sanitized == null) return;
    widget.onModalOverlayChanged?.call(true);
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          key: Key('text-studio-svg-zoom-${card.id}'),
          backgroundColor: c.raised,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: c.border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620, maxHeight: 560),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          card.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(
                            13.5,
                            weight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () => Navigator.pop(ctx),
                        borderRadius: BorderRadius.circular(5),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(Icons.close, size: 15, color: c.muted),
                        ),
                      ),
                    ],
                  ),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: c.bg,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: c.border),
                      ),
                      child: Center(
                        child: SvgPicture.string(
                          sanitized,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                  if (card.summary.trim().isNotEmpty)
                    Text(
                      card.summary.trim(),
                      style: UiText.sans(11.5, color: c.muted, height: 1.45),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    } finally {
      widget.onModalOverlayChanged?.call(false);
    }
  }

  Widget _buildBoardTab(UiColors c, AppLocalizations l, TextStory story) {
    final cards = story.boardCards;
    final sceneCards = cards.where((card) => card.isScene).toList();
    final regularCards = cards.where((card) => !card.isScene).toList();
    final activeScene = sceneCards.isEmpty
        ? null
        : sceneCards
                  .where((card) => card.id == widget.activeSceneId)
                  .firstOrNull ??
              sceneCards.first;
    final hasManualNotes =
        story.memory.trim().isNotEmpty || story.authorsNote.trim().isNotEmpty;
    final notesOpen = _boardNotesExpanded;
    final activePersona = widget.data.activePersona;
    final personas = widget.data.personas;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (widget.actions.onBindStoryPersona != null || personas.isNotEmpty)
          Container(
            key: const Key('text-studio-board-persona-card'),
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.border),
            ),
            child: Row(
              spacing: 8,
              children: [
                if (activePersona != null)
                  TextPersonaAvatar(
                    persona: activePersona,
                    imageResolver: widget.data.visualImageResolver,
                    size: 28,
                    radius: 7,
                  )
                else
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: c.control,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: c.border),
                    ),
                    alignment: Alignment.center,
                    child: TextCodexIcon.personas(size: 14, color: c.muted),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        activePersona?.name ?? l.rpBindTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          12,
                          weight: FontWeight.w600,
                          color: activePersona != null ? c.ink : c.muted,
                        ),
                      ),
                      Text(
                        activePersona != null &&
                                activePersona.summary.trim().isNotEmpty
                            ? activePersona.summary.trim()
                            : activePersona == null
                            ? l.rpBindHint
                            : l.rpCurrentLead,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(10.5, color: c.faint),
                      ),
                    ],
                  ),
                ),
                if (widget.actions.onBindStoryPersona != null)
                  UiAnchoredMenu(
                    items: [
                      UiMenuItem(
                        label: l.rpNobody,
                        checked: activePersona == null,
                        onTap: () =>
                            widget.actions.onBindStoryPersona!(story.id, null),
                      ),
                      for (final p in personas.where((x) => !x.isEntity))
                        UiMenuItem(
                          label: p.name,
                          checked: p.id == story.personaId,
                          trailing: p.isDefault ? l.common_default : null,
                          onTap: () => widget.actions.onBindStoryPersona!(
                            story.id,
                            p.id,
                          ),
                        ),
                      if (widget.actions.onCreatePersona != null)
                        UiMenuItem(
                          label: l.gen_addCharacter,
                          glyph: UiGlyphs.plus,
                          divider: true,
                          onTap: () => _openPersonaDialog(),
                        ),
                    ],
                    trigger: (open) => UiBtn(
                      size: UiBtnSize.small,
                      tone: UiBtnTone.ghost,
                      onTap: open,
                      key: const Key('rp-pick-lead'),
                      tooltip: l.rpBindTitle,
                      children: [
                        Text(l.refs_switch),
                        const UiGlyph(UiGlyphs.chevronDown, size: 12),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        Row(
          children: [
            Text(
              l.textStudio_tabBoard,
              style: UiText.sans(11.5, weight: FontWeight.w600, color: c.muted),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
              decoration: BoxDecoration(
                color: c.control,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '${cards.length}',
                style: UiText.mono(10, color: c.muted),
              ),
            ),
            const Spacer(),
            if (widget.actions.onOpenBoardAgent != null ||
                widget.actions.onOpenSceneForge != null) ...[
              Tooltip(
                message: l.textStudio_boardAgentTooltip,
                child: MaintenanceHazardButton(
                  key: const Key('text-studio-board-forge-btn'),
                  label: l.textStudio_sceneForgeBtn,
                  active: widget.data.boardAgentOpen,
                  onTap: () {
                    if (widget.actions.onOpenBoardAgent != null) {
                      widget.actions.onOpenBoardAgent!();
                    } else if (activeScene != null) {
                      widget.actions.onOpenSceneForge?.call(activeScene);
                    }
                  },
                ),
              ),
              const SizedBox(width: 6),
            ],
            _OutlinedMiniButton(
              key: const Key('text-studio-board-add-card'),
              icon: Icons.add,
              label: l.textStudio_boardAddCard,
              onTap: () => _openBoardCardDialog(),
            ),
          ],
        ),
        if (activeScene != null)
          _StorySceneDockedStage(
            key: Key('text-studio-scene-stage-${activeScene.id}'),
            scenes: sceneCards,
            activeScene: activeScene,
            generating: widget.data.generating,
            poppedOut: widget.scenePoppedOut,
            paused: widget.scenePaused,
            hiddenForModal: widget.hiddenForModal,
            viewportBuilder: widget.sceneViewportBuilder,
            onSelectScene: (id) => widget.onSelectScene?.call(id),
            onReorderScenes:
                sceneCards.length > 1 &&
                    widget.actions.onReorderBoardCards != null
                ? (orderedSceneIds) => widget.actions.onReorderBoardCards!([
                    ...orderedSceneIds,
                    ...regularCards.map((r) => r.id),
                  ])
                : null,
            onTogglePopout: (open) => widget.onToggleScenePopout?.call(open),
            onTogglePause: () => widget.onToggleScenePaused?.call(),
            onToggleCollapse: () =>
                widget.actions.onToggleBoardCardCollapsed?.call(activeScene.id),
            onTogglePin: () =>
                widget.actions.onToggleBoardCardPinned?.call(activeScene.id),
            onRollback:
                activeScene.canRollbackScene &&
                    widget.actions.onRollbackBoardScene != null
                ? () =>
                      widget.actions.onRollbackBoardScene!.call(activeScene.id)
                : null,
            onDelete: () =>
                widget.actions.onRemoveBoardCard?.call(activeScene.id),
            onSetState: (patch) => widget.actions.onPatchBoardCardState?.call(
              activeScene.id,
              patch,
            ),
            onSendAction: (text, mode) =>
                widget.actions.onSendSceneAction?.call(text, mode),
            onFillInput: (text, mode) =>
                widget.onFillComposer?.call(text, mode),
          ),
        if (cards.isEmpty &&
            widget.data.workbenchScope ==
                TextStudioWorkbenchScope.adventureOnly)
          Padding(
            key: const Key('text-studio-board-empty'),
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              l.rpPanelHint,
              style: UiText.sans(11.5, color: c.muted, height: 1.5),
            ),
          )
        else if (cards.isEmpty)
          Container(
            key: const Key('text-studio-board-empty'),
            padding: const EdgeInsets.fromLTRB(14, 18, 14, 18),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: c.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: 8,
              children: [
                Icon(
                  Icons.dashboard_customize_outlined,
                  size: 22,
                  color: c.faint,
                ),
                Text(
                  l.textStudio_boardEmptyTitle,
                  textAlign: TextAlign.center,
                  style: UiText.sans(12, weight: FontWeight.w600, color: c.ink),
                ),
                Text(
                  l.textStudio_boardEmptyHint,
                  textAlign: TextAlign.center,
                  style: UiText.sans(11, color: c.faint, height: 1.5),
                ),
              ],
            ),
          )
        else if (regularCards.isNotEmpty)
          ReorderableListView.builder(
            key: const Key('text-studio-board-reorder-list'),
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            proxyDecorator: (child, index, animation) => Material(
              color: Colors.transparent,
              elevation: 6,
              shadowColor: Colors.black.withValues(alpha: c.dark ? .45 : .14),
              borderRadius: BorderRadius.circular(8),
              child: child,
            ),
            itemCount: regularCards.length,
            onReorderItem: (oldIndex, newIndex) {
              if (oldIndex == newIndex) return;
              final reordered = [...regularCards];
              final moved = reordered.removeAt(oldIndex);
              reordered.insert(newIndex, moved);
              widget.actions.onReorderBoardCards?.call([
                ...sceneCards.map((s) => s.id),
                ...reordered.map((r) => r.id),
              ]);
            },
            itemBuilder: (context, index) {
              final card = regularCards[index];
              final canDrag =
                  regularCards.length > 1 &&
                  widget.actions.onReorderBoardCards != null;
              return Padding(
                key: ValueKey('board-card-item-${card.id}'),
                padding: EdgeInsets.only(
                  bottom: index == regularCards.length - 1 ? 0 : 10,
                ),
                child: _StoryBoardCardTile(
                  key: Key('text-studio-board-card-${card.id}'),
                  card: card,
                  dragIndex: canDrag ? index : null,
                  onToggleCollapse: () =>
                      widget.actions.onToggleBoardCardCollapsed?.call(card.id),
                  onTogglePin: () =>
                      widget.actions.onToggleBoardCardPinned?.call(card.id),
                  onEdit: () => _openBoardCardDialog(editing: card),
                  onDelete: () =>
                      widget.actions.onRemoveBoardCard?.call(card.id),
                  onToggleListItem: (idx) => widget
                      .actions
                      .onToggleBoardListItemChecked
                      ?.call(card.id, idx),
                  onZoomSvg: card.kind == TextStoryBoardCardKind.svg
                      ? () => _openSvgZoomDialog(card)
                      : null,
                ),
              );
            },
          ),
        // 折叠式故事背景与常驻导演提示抽屉（去 NAI 术语，默认收起）
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  key: const Key('text-studio-board-notes-toggle'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _boardNotesExpanded = !notesOpen),
                  child: Row(
                    children: [
                      Icon(
                        notesOpen
                            ? Icons.keyboard_arrow_down
                            : Icons.keyboard_arrow_right,
                        size: 15,
                        color: c.muted,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          l.textStudio_thirdPartyNotesTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(
                            11.5,
                            weight: FontWeight.w600,
                            color: c.muted,
                          ),
                        ),
                      ),
                      if (!notesOpen && hasManualNotes)
                        Container(
                          width: 6,
                          height: 6,
                          margin: const EdgeInsets.only(right: 2),
                          decoration: BoxDecoration(
                            color: c.accent.withValues(alpha: .78),
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (notesOpen) ...[
                const SizedBox(height: 10),
                Text(
                  l.textStudio_boardNotesBackground,
                  style: UiText.sans(11, color: c.faint),
                ),
                const SizedBox(height: 4),
                TextStudioInputField(
                  key: const Key('text-studio-board-notes-memory-input'),
                  controller: _memoryCtrl,
                  minLines: 8,
                  maxLines: 22,
                  onChanged: widget.actions.onUpdateMemory,
                ),
                const SizedBox(height: 10),
                Text(
                  l.textStudio_boardNotesDirector,
                  style: UiText.sans(11, color: c.faint),
                ),
                const SizedBox(height: 4),
                TextStudioInputField(
                  key: const Key('text-studio-board-notes-director-input'),
                  controller: _noteCtrl,
                  minLines: 6,
                  maxLines: 16,
                  onChanged: widget.actions.onUpdateAuthorsNote,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMemoryTab(UiColors c, AppLocalizations l, TextStory story) {
    final memTokens = estimateTextTokens(story.memory);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _InspectorCard(
          title: l.textStudio_memoryTitle,
          trailing: Text(
            '$memTokens tok · ${l.textStudio_pinnedTop}',
            style: UiText.mono(10.5, color: c.faint),
          ),
          child: TextStudioInputField(
            controller: _memoryCtrl,
            minLines: 7,
            maxLines: 20,
            onChanged: widget.actions.onUpdateMemory,
          ),
        ),
        _InspectorCard(
          title: l.textStudio_authorsNoteTitle,
          trailing: Text(
            l.textStudio_insertDepth,
            style: UiText.mono(10.5, color: c.faint),
          ),
          child: TextStudioInputField(
            controller: _noteCtrl,
            minLines: 5,
            maxLines: 14,
            onChanged: widget.actions.onUpdateAuthorsNote,
          ),
        ),
        if (story.isOfficialEngine)
          _InspectorCard(
            key: const Key('text-studio-attg-card'),
            title: l.textStudio_attgTitle,
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: c.control,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: c.border),
              ),
              child: Text(
                l.textStudio_recommended,
                style: UiText.sans(
                  10.5,
                  weight: FontWeight.w500,
                  color: c.muted,
                ),
              ),
            ),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        l.textStudio_genre,
                        style: UiText.sans(11, color: c.faint),
                      ),
                      TextStudioInputField(
                        controller: _genreCtrl,
                        onChanged: (v) =>
                            widget.actions.onUpdateGenreTags(genre: v),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        l.textStudio_tags,
                        style: UiText.sans(11, color: c.faint),
                      ),
                      TextStudioInputField(
                        controller: _tagsCtrl,
                        onChanged: (v) =>
                            widget.actions.onUpdateGenreTags(tags: v),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildLoreTab(
    UiColors c,
    AppLocalizations l,
    TextStory story,
    List<TextLorebookEntry> storyLorebooks,
    Set<String> triggeredIds,
    List<TextLorebookEntry> triggeredList,
  ) {
    final q = _loreFilter.text.trim().toLowerCase();
    final loreEval = story.isThirdPartyEngine
        ? widget.data.thirdPartyContextStats?.loreEvaluation
        : widget.data.contextAssembly?.loreEvaluation;
    final effectiveCats = _effectiveCategoriesForStory(story, storyLorebooks);
    final catCounts = <String, int>{};
    for (final e in storyLorebooks) {
      catCounts[e.category] = (catCounts[e.category] ?? 0) + 1;
    }
    final activeCatFilter =
        _loreCategoryFilter == null ||
            _loreCategoryFilter!.isEmpty ||
            effectiveCats.contains(_loreCategoryFilter)
        ? _loreCategoryFilter
        : null;

    final filtered = storyLorebooks.where((e) {
      if (_loreOnlyTriggered && !(triggeredIds.contains(e.id) && e.enabled)) {
        return false;
      }
      if (activeCatFilter != null && e.category != activeCatFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return e.name.toLowerCase().contains(q) ||
          e.category.toLowerCase().contains(q) ||
          e.keys.any((k) => k.toLowerCase().contains(q)) ||
          e.secondaryKeys.any((k) => k.toLowerCase().contains(q));
    }).toList();

    final triggeredTokens = loreEval != null
        ? loreEval.totalTokens
        : triggeredList.fold<int>(0, (sum, e) => sum + e.estimatedTokens);
    final groupById = {for (final g in widget.data.lorebookGroups) g.id: g};

    List<TextLorebookEntry> sortEntries(List<TextLorebookEntry> items) {
      final active = <TextLorebookEntry>[];
      final rest = <TextLorebookEntry>[];
      for (final e in items) {
        if (triggeredIds.contains(e.id) && e.enabled) {
          active.add(e);
        } else {
          rest.add(e);
        }
      }
      return [...active, ...rest];
    }

    final categoryIcons = _effectiveCategoryIconsForStory(story);

    Future<void> pickEntryIcon(TextLorebookEntry entry) async {
      final effective = LorebookCategories.resolveEntryIcon(
        entry,
        categoryIcons: categoryIcons,
      );
      widget.onModalOverlayChanged?.call(true);
      try {
        final picked = await showTextStudioIconPickerDialog(
          context,
          selected: entry.iconName,
          fallbackIcon: effective,
          title: '「${entry.name}」图标',
        );
        if (picked == null || !mounted) return;
        widget.actions.onUpdateLorebook(
          picked.isEmpty
              ? entry.copyWith(clearIconName: true)
              : entry.copyWith(iconName: picked),
        );
      } finally {
        widget.onModalOverlayChanged?.call(false);
      }
    }

    Widget buildLoreRow(TextLorebookEntry entry, {required bool showCategory}) {
      return _LoreCard(
        key: Key('text-studio-lore-card-${entry.id}'),
        entry: entry,
        sharedGroupName: entry.groupId != null
            ? groupById[entry.groupId]?.name
            : null,
        availableCategories: effectiveCats,
        categoryIcons: categoryIcons,
        showCategoryTag: showCategory,
        isOfficialNai: story.isOfficialEngine,
        triggered: triggeredIds.contains(entry.id),
        hitItem: loreEval?.activeFor(entry.id),
        skippedItem: loreEval?.skippedFor(entry.id),
        expanded: _expandedLoreId == entry.id,
        onToggleExpand: () => setState(
          () => _expandedLoreId = _expandedLoreId == entry.id ? null : entry.id,
        ),
        onPickIcon: () => unawaited(pickEntryIcon(entry)),
        onOpenAdvanced: () => _openEditLoreDialog(entry),
        onConvertToPersona:
            !story.isOfficialEngine &&
                widget.actions.onConvertLoreToPersona != null
            ? () => widget.actions.onConvertLoreToPersona!(entry.id)
            : null,
        onToggleEnabled: () => widget.actions.onToggleLorebook(entry.id),
        onUpdate: widget.actions.onUpdateLorebook,
        onDelete: () => widget.actions.onDeleteLorebook(entry.id),
      );
    }

    final uncatCount = catCounts[LorebookCategories.uncategorized] ?? 0;
    final visibleFilterCats = [
      for (final cat in effectiveCats)
        if ((catCounts[cat] ?? 0) > 0 ||
            storyLorebooks.isEmpty ||
            activeCatFilter == cat)
          cat,
    ];
    final useGrouped = _loreGroupedView && activeCatFilter == null;

    // 组织分组（按故事自定义分类顺序，未分类放末尾，仅展示非空组）
    final sections =
        <({String key, String label, List<TextLorebookEntry> items})>[];
    if (useGrouped) {
      final byCat = <String, List<TextLorebookEntry>>{};
      for (final e in filtered) {
        (byCat[e.category] ??= []).add(e);
      }
      for (final cat in effectiveCats) {
        final list = byCat.remove(cat);
        if (list != null && list.isNotEmpty) {
          sections.add((key: cat, label: cat, items: sortEntries(list)));
        }
      }
      for (final entry in byCat.entries) {
        if (entry.key.isNotEmpty && entry.value.isNotEmpty) {
          sections.add((
            key: entry.key,
            label: entry.key,
            items: sortEntries(entry.value),
          ));
        }
      }
      final uncat = byCat[LorebookCategories.uncategorized];
      if (uncat != null && uncat.isNotEmpty) {
        sections.add((
          key: LorebookCategories.uncategorized,
          label: '未分类',
          items: sortEntries(uncat),
        ));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          spacing: 5,
          children: [
            Expanded(
              child: TextStudioInputField(
                controller: _loreFilter,
                hint: l.textStudio_loreSearch,
                onChanged: (_) => setState(() {}),
              ),
            ),
            _OutlinedMiniButton(
              icon: Icons.add,
              label: l.textStudio_addTag,
              onTap: _openNewLoreDialog,
            ),
            if (widget.actions.onUpdateLorebookCategories != null)
              Tooltip(
                message: '管理世界书分类',
                child: InkWell(
                  key: const Key('text-studio-lore-manage-categories-btn'),
                  onTap: () =>
                      _openManageStoryLoreCategories(story, storyLorebooks),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.control,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: c.border),
                    ),
                    child: Icon(
                      Icons.sell_outlined,
                      size: 13.5,
                      color: c.muted,
                    ),
                  ),
                ),
              ),
          ],
        ),
        // 常驻紧凑单色筛选条（全部 / 已命中 / 故事自定义分类；支持鼠标滚轮横向直滚 + 两端渐隐）
        _SuggestionStrip(
          key: const Key('text-studio-lore-filter-bar'),
          maskKey: null,
          child: Row(
            spacing: 4,
            children: [
              _FilterChipPill(
                label: '全部',
                selected: activeCatFilter == null && !_loreOnlyTriggered,
                onTap: () => setState(() {
                  _loreCategoryFilter = null;
                  _loreOnlyTriggered = false;
                }),
              ),
              _FilterChipPill(
                label: '已命中 ${triggeredIds.length}',
                selected: _loreOnlyTriggered,
                onTap: () =>
                    setState(() => _loreOnlyTriggered = !_loreOnlyTriggered),
              ),
              if (visibleFilterCats.isNotEmpty || uncatCount > 0)
                Container(
                  width: 1,
                  height: 12,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  color: c.border,
                ),
              for (final cat in visibleFilterCats)
                _FilterChipPill(
                  label: (catCounts[cat] ?? 0) > 0
                      ? '$cat ${catCounts[cat]}'
                      : cat,
                  selected: activeCatFilter == cat,
                  onTap: () => setState(
                    () => _loreCategoryFilter = activeCatFilter == cat
                        ? null
                        : cat,
                  ),
                ),
              if (uncatCount > 0 || activeCatFilter == '')
                _FilterChipPill(
                  label: uncatCount > 0 ? '未分类 $uncatCount' : '未分类',
                  selected: activeCatFilter == '',
                  onTap: () => setState(
                    () =>
                        _loreCategoryFilter = activeCatFilter == '' ? null : '',
                  ),
                ),
            ],
          ),
        ),
        if ((widget.data.lorebookGroups.isNotEmpty &&
                widget.actions.onToggleStoryLoreGroup != null) ||
            (story.isThirdPartyEngine &&
                widget.actions.onToggleStoryUseGeneralAssets != null))
          Builder(
            builder: (_) {
              final allGroups = widget.data.lorebookGroups;
              final mountedGroups = allGroups
                  .where((g) => story.attachedLoreGroupIds.contains(g.id))
                  .toList(growable: false);
              final visibleGroups = _sharedGroupsExpanded
                  ? allGroups
                  : mountedGroups;
              final showGeneralChip =
                  story.isThirdPartyEngine &&
                  widget.actions.onToggleStoryUseGeneralAssets != null &&
                  (_sharedGroupsExpanded || story.useGeneralAssets);
              final hasVisibleItems =
                  visibleGroups.isNotEmpty || showGeneralChip;
              return AnimatedContainer(
                key: const Key('text-studio-shared-groups-tray'),
                duration: const Duration(milliseconds: 120),
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: _sharedGroupsExpanded ? c.strong : c.border,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        key: const Key('text-studio-shared-groups-toggle'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(
                          () => _sharedGroupsExpanded = !_sharedGroupsExpanded,
                        ),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            8,
                            6,
                            9,
                            !hasVisibleItems || _sharedGroupsExpanded ? 6 : 5,
                          ),
                          child: Row(
                            spacing: 4,
                            children: [
                              Icon(
                                _sharedGroupsExpanded
                                    ? Icons.keyboard_arrow_down_rounded
                                    : Icons.keyboard_arrow_right_rounded,
                                size: 14,
                                color: _sharedGroupsExpanded ? c.ink : c.faint,
                              ),
                              Text(
                                '挂载设定包',
                                style: UiText.sans(
                                  11,
                                  weight: FontWeight.w600,
                                  color: _sharedGroupsExpanded
                                      ? c.ink
                                      : c.muted,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                _sharedGroupsExpanded
                                    ? '收起'
                                    : (mountedGroups.isEmpty &&
                                              !story.useGeneralAssets
                                          ? '+ 挂载'
                                          : (mountedGroups.isEmpty
                                                ? '通用素材库 · + 挂载'
                                                : '${mountedGroups.length} 包${story.useGeneralAssets ? ' + 通用' : ''} · + 挂载')),
                                style: UiText.mono(
                                  10,
                                  color: _sharedGroupsExpanded
                                      ? c.accent
                                      : c.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (hasVisibleItems)
                      Container(
                        padding: EdgeInsets.fromLTRB(
                          9,
                          _sharedGroupsExpanded ? 7 : 0,
                          9,
                          8,
                        ),
                        decoration: _sharedGroupsExpanded
                            ? BoxDecoration(
                                border: Border(
                                  top: BorderSide(color: c.border),
                                ),
                              )
                            : null,
                        child: Wrap(
                          spacing: 5,
                          runSpacing: 5,
                          children: [
                            for (final g in visibleGroups)
                              Builder(
                                builder: (_) {
                                  final isMounted = story.attachedLoreGroupIds
                                      .contains(g.id);
                                  final isEdited =
                                      isMounted &&
                                      story.hasExclusionsForGroup(g.id);
                                  final canTune =
                                      isMounted &&
                                      widget
                                              .actions
                                              .onToggleStoryGroupExclusion !=
                                          null;
                                  return Tooltip(
                                    message: _sharedGroupsExpanded
                                        ? (isMounted
                                              ? '点击取消挂载（可点右侧微调按钮局部删减）'
                                              : '点击挂载到此会话')
                                        : (canTune
                                              ? '点击本会话局部微调（删减场景/音频/角色/词条，不污染设定库母包）'
                                              : '点击展开管理挂载设定包'),
                                    child: _SharedGroupToggleChip(
                                      key: Key(
                                        'text-studio-shared-group-chip-${g.id}',
                                      ),
                                      label: g.name,
                                      selected: isMounted,
                                      badgeText: isEdited ? '已微调' : null,
                                      leadingCodexIcon: g.isLightweightLorebook
                                          ? TextCodexIconKind.lightLorebook
                                          : TextCodexIconKind.worldProject,
                                      onTune: _sharedGroupsExpanded && canTune
                                          ? () => _openStoryPackTuneDialog(
                                              story,
                                              g,
                                            )
                                          : null,
                                      onTap: _sharedGroupsExpanded
                                          ? () =>
                                                widget
                                                    .actions
                                                    .onToggleStoryLoreGroup!(
                                                  story.id,
                                                  g.id,
                                                )
                                          : (canTune
                                                ? () =>
                                                      _openStoryPackTuneDialog(
                                                        story,
                                                        g,
                                                      )
                                                : () => setState(
                                                    () =>
                                                        _sharedGroupsExpanded =
                                                            true,
                                                  )),
                                    ),
                                  );
                                },
                              ),
                            if (showGeneralChip)
                              Tooltip(
                                message: story.useGeneralAssets
                                    ? '已启用通用素材库（通用背景/自定义配乐/通用词条），点击关闭'
                                    : '点击启用全局通用素材库（基础声库默认始终可用）',
                                child: _SharedGroupToggleChip(
                                  key: const Key(
                                    'text-studio-shared-group-chip-general',
                                  ),
                                  label: '通用素材库',
                                  selected: story.useGeneralAssets,
                                  leadingCodexIcon:
                                      TextCodexIconKind.generalPool,
                                  onTap: () => widget
                                      .actions
                                      .onToggleStoryUseGeneralAssets!(story.id),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Row(
            children: [
              Builder(
                builder: (_) {
                  final summaryText = l.textStudio_loreHitRatio(
                    triggeredIds.length,
                    storyLorebooks.length,
                    triggeredTokens,
                  );
                  final hitPrefix = '${triggeredIds.length}';
                  if (triggeredIds.isNotEmpty &&
                      summaryText.startsWith(hitPrefix)) {
                    return Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: hitPrefix,
                            style: UiText.mono(
                              10.5,
                              weight: FontWeight.w600,
                              color: c.ink,
                            ),
                          ),
                          TextSpan(
                            text: summaryText.substring(hitPrefix.length),
                            style: UiText.mono(10.5, color: c.muted),
                          ),
                        ],
                      ),
                    );
                  }
                  return Text(
                    summaryText,
                    style: UiText.mono(10.5, color: c.muted),
                  );
                },
              ),
              const Spacer(),
              InkWell(
                key: const Key('text-studio-lore-group-toggle'),
                onTap: () =>
                    setState(() => _loreGroupedView = !_loreGroupedView),
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 3,
                    children: [
                      Icon(
                        _loreGroupedView
                            ? Icons.folder_open_outlined
                            : Icons.format_list_bulleted_rounded,
                        size: 12,
                        color: c.muted,
                      ),
                      Text(
                        _loreGroupedView ? '分组' : '列表',
                        style: UiText.sans(10.5, color: c.muted),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (filtered.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.border),
            ),
            child: Text(
              storyLorebooks.isEmpty ? '暂无世界书词条' : '当前筛选下无匹配词条',
              textAlign: TextAlign.center,
              style: UiText.sans(11.5, color: c.faint),
            ),
          )
        else if (useGrouped)
          for (final sec in sections) ...[
            Builder(
              builder: (_) {
                final collapsed = _collapsedLoreGroups.contains(sec.key);
                final secHits = sec.items
                    .where((e) => triggeredIds.contains(e.id) && e.enabled)
                    .toList();
                final secHitTok = secHits.fold<int>(
                  0,
                  (sum, e) => sum + e.estimatedTokens,
                );
                return Column(
                  key: Key('text-studio-lore-group-${sec.key}'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: [
                    InkWell(
                      onTap: () => setState(() {
                        if (collapsed) {
                          _collapsedLoreGroups.remove(sec.key);
                        } else {
                          _collapsedLoreGroups.add(sec.key);
                        }
                      }),
                      borderRadius: BorderRadius.circular(5),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 3,
                          vertical: 3,
                        ),
                        child: Row(
                          spacing: 6,
                          children: [
                            Expanded(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 4,
                                children: [
                                  Icon(
                                    collapsed
                                        ? Icons.keyboard_arrow_right_rounded
                                        : Icons.keyboard_arrow_down_rounded,
                                    size: 14,
                                    color: c.muted,
                                  ),
                                  if (sec.key.isNotEmpty)
                                    UiBlockIcon(
                                      LorebookCategories.resolveCategoryIcon(
                                        sec.key,
                                        customIcons: categoryIcons,
                                      ),
                                      size: 12,
                                      color: c.muted,
                                    ),
                                  Flexible(
                                    child: Text(
                                      sec.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: UiText.sans(
                                        11,
                                        weight: FontWeight.w600,
                                        color: c.muted,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    secHits.isNotEmpty
                                        ? '${secHits.length}/${sec.items.length}'
                                        : '${sec.items.length}',
                                    style: UiText.mono(
                                      10,
                                      color: secHits.isNotEmpty
                                          ? c.muted
                                          : c.faint,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (secHitTok > 0)
                              Text(
                                '${secHitTok}t',
                                style: UiText.mono(10, color: c.faint),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (!collapsed)
                      for (final entry in sec.items)
                        buildLoreRow(entry, showCategory: false),
                  ],
                );
              },
            ),
          ]
        else
          for (final entry in sortEntries(filtered))
            buildLoreRow(entry, showCategory: activeCatFilter == null),
      ],
    );
  }

  Future<void> _openSaveCurrentPresetDialog(
    TextGenerationParams current,
  ) async {
    final c = context.ui;
    final l = context.l10n;
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: c.raised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.border),
        ),
        child: SizedBox(
          width: 400,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(
                  l.textStudio_saveAsPreset,
                  style: UiText.sans(14, weight: FontWeight.w600, color: c.ink),
                ),
                Text(
                  widget.data.activeModel.isOfficialNai
                      ? 'T ${current.temperature.toStringAsFixed(2)}  ·  P ${current.topP.toStringAsFixed(2)}  ·  ${current.maxTokens} tok'
                      : 'T ${current.temperature.toStringAsFixed(2)}  ·  P ${current.topP.toStringAsFixed(2)}',
                  style: UiText.mono(11, color: c.muted),
                ),
                TextStudioInputField(
                  controller: nameCtrl,
                  hint: l.textStudio_presetNameHint,
                  autofocus: true,
                ),
                TextStudioInputField(
                  controller: descCtrl,
                  hint: l.textStudio_presetDescHint,
                  minLines: 2,
                  maxLines: 3,
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  spacing: 8,
                  children: [
                    UiChipButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      children: [Text(l.common_cancel)],
                    ),
                    UiChipButton(
                      primary: true,
                      onPressed: () => Navigator.pop(ctx, true),
                      children: [Text(l.common_confirm)],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      widget.actions.onSaveCustomPreset?.call(
        name: nameCtrl.text.trim(),
        description: descCtrl.text.trim(),
        params: current,
      );
    }
    nameCtrl.dispose();
    descCtrl.dispose();
  }

  Widget _buildSuggestionsConfigCard(UiColors c, AppLocalizations l) {
    final prefs = widget.data.readingPrefs;
    final models = widget.data.availableModels;
    final configuredModelKey = prefs.suggestionsModelKey.trim();
    final hasConfigured =
        configuredModelKey.isNotEmpty &&
        models.any((m) => m.selectionKey == configuredModelKey);
    final effectiveModelKey = hasConfigured ? configuredModelKey : '';
    final targetModel = hasConfigured
        ? models.firstWhere((m) => m.selectionKey == configuredModelKey)
        : widget.data.activeModel;

    final efforts = targetModel.effectiveReasoningEfforts;
    final lowestEffort = targetModel.lowestReasoningEffort;
    final effortItems = <String>[
      'min',
      'auto',
      for (final e in efforts)
        if (e != 'min' && e != 'auto') e,
    ];
    final currentEffort = effortItems.contains(prefs.suggestionsReasoningEffort)
        ? prefs.suggestionsReasoningEffort
        : 'min';

    String effortLabel(String effort) {
      if (effort == 'min') {
        if (lowestEffort != null) {
          return '${l.textStudio_suggestionsEffortLowest} (${reasoningEffortLabel(l, lowestEffort)})';
        }
        return l.textStudio_suggestionsEffortLowest;
      }
      if (effort == 'auto') return l.textStudio_reasoningAuto;
      return reasoningEffortLabel(l, effort);
    }

    return _InspectorCard(
      key: const Key('text-studio-suggestions-config-card'),
      title: l.textStudio_suggestionsConfigTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 9,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(
                l.textStudio_suggestionsModelLabel,
                style: UiText.sans(11, color: c.faint),
              ),
              StudioSelect<String>(
                key: const Key('text-studio-suggestions-model-dropdown'),
                compact: true,
                value: effectiveModelKey,
                options: [
                  StudioSelectOption<String>(
                    value: '',
                    label: l.textStudio_suggestionsFollowCurrent,
                  ),
                  for (final m in models)
                    StudioSelectOption<String>(
                      value: m.selectionKey,
                      label: '${m.displayName} · ${m.badge}',
                    ),
                ],
                onChanged: (v) {
                  widget.actions.onUpdateReadingPrefs(
                    prefs.copyWith(suggestionsModelKey: v),
                  );
                },
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(
                l.textStudio_suggestionsEffortLabel,
                style: UiText.sans(11, color: c.faint),
              ),
              StudioSelect<String>(
                key: const Key('text-studio-suggestions-effort-dropdown'),
                compact: true,
                value: currentEffort,
                options: [
                  for (final e in effortItems)
                    StudioSelectOption<String>(value: e, label: effortLabel(e)),
                ],
                onChanged: (v) {
                  widget.actions.onUpdateReadingPrefs(
                    prefs.copyWith(suggestionsReasoningEffort: v),
                  );
                },
              ),
            ],
          ),
          if (models.any((m) => !m.isOfficialNai)) ...[
            Builder(
              builder: (_) {
                final thirdPartyModels = models
                    .where((m) => !m.isOfficialNai)
                    .toList();
                final forgeKey = prefs.sceneForgeModelKey.trim();
                final hasForge =
                    forgeKey.isNotEmpty &&
                    thirdPartyModels.any((m) => m.selectionKey == forgeKey);
                final effectiveForgeKey = hasForge ? forgeKey : '';
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: [
                    Row(
                      spacing: 5,
                      children: [
                        SceneForgeIcon(
                          size: 12,
                          color: maintenanceAccentColor(c),
                        ),
                        Text(
                          l.textStudio_sceneForgeModelLabel,
                          style: UiText.sans(11, color: c.faint),
                        ),
                      ],
                    ),
                    StudioSelect<String>(
                      key: const Key('text-studio-scene-forge-model-dropdown'),
                      compact: true,
                      value: effectiveForgeKey,
                      options: [
                        StudioSelectOption<String>(
                          value: '',
                          label: l.textStudio_suggestionsFollowCurrent,
                        ),
                        for (final m in thirdPartyModels)
                          StudioSelectOption<String>(
                            value: m.selectionKey,
                            label: '${m.displayName} (${m.badge})',
                          ),
                      ],
                      onChanged: (v) {
                        widget.actions.onUpdateReadingPrefs(
                          prefs.copyWith(sceneForgeModelKey: v),
                        );
                      },
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildParamsTab(UiColors c, AppLocalizations l, TextStory story) {
    final p = story.params;
    final customPresets = widget.data.customPresets;
    final model = widget.data.activeModel;
    final isThirdParty = story.isThirdPartyEngine;

    if (isThirdParty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          // 0. 沉浸声场与瞬发音效混音台（专驻右侧参数面板，零侵入主画布与底部输入框）
          TextStudioSoundscapePanel(
            story: story,
            state: widget.data.soundscape,
            effectiveAudioEntries: widget.data.activeAudioEntries,
            generalAssets: widget.data.generalAssets,
            actions: widget.actions,
          ),

          // 0.5 通用视觉舞台素材（角色分层立绘 / 道具巨物 / 场景背景图，专驻右侧参数面板）
          TextStudioVisualPanel(
            story: story,
            personas: widget.data.personas,
            lorebookGroups: widget.data.lorebookGroups,
            effectiveBackdrops: widget.data.activeStageBackdrops,
            liveSnapshot: widget.data.visualStageLive,
            imageResolver: widget.data.visualImageResolver,
            actions: widget.actions,
          ),

          // 1. 本故事前置提示词（内置提示词前）+ 补充系统提示词
          _InspectorCard(
            key: const Key('text-studio-third-party-prompt-card'),
            title: l.textStudio_storyPrefixTitle,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Text(
                  l.textStudio_storyPrefixHint,
                  style: UiText.sans(10.5, color: c.faint, height: 1.45),
                ),
                TextStudioInputField(
                  key: const Key('text-studio-story-prefix-input'),
                  controller: _prefixCtrl,
                  minLines: 4,
                  maxLines: 14,
                  onChanged: (v) => widget.actions.onUpdateParams(
                    p.copyWith(systemPromptPrefix: v),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  l.textStudio_systemPrompt,
                  style: UiText.sans(11, color: c.faint),
                ),
                TextStudioInputField(
                  controller: _sysCtrl,
                  minLines: 4,
                  maxLines: 12,
                  onChanged: (v) => widget.actions.onUpdateParams(
                    p.copyWith(systemPrompt: v),
                  ),
                ),
                const SizedBox(height: 4),
                _PromptModulesInlineTray(
                  modules: p.promptModules,
                  onOpenEditor: (focusId) => _openPromptModulesDialog(
                    story,
                    initialSelectedId: focusId,
                  ),
                  onDisableModule: (moduleId) {
                    final next = [
                      for (final m in p.promptModules)
                        m.id == moduleId ? m.copyWith(enabled: false) : m,
                    ];
                    widget.actions.onUpdateParams(
                      p.copyWith(promptModules: next),
                    );
                  },
                ),
              ],
            ),
          ),

          // 2. 思维链保留模式 + 会话压缩设置（第三方 Pi 引擎专属）
          _InspectorCard(
            key: const Key('text-studio-third-party-session-card'),
            title: l.textStudio_compactionTitle,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    key: const Key('text-studio-keep-thinking-toggle'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => widget.actions.onUpdateParams(
                      p.copyWith(keepThinkingHistory: !p.keepThinkingHistory),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                l.textStudio_keepThinkingToggle,
                                style: UiText.sans(
                                  11.5,
                                  weight: FontWeight.w600,
                                  color: c.ink,
                                ),
                              ),
                            ),
                            UiSwitch(value: p.keepThinkingHistory),
                          ],
                        ),
                        Text(
                          l.textStudio_keepThinkingHint,
                          style: UiText.sans(
                            10.5,
                            color: c.faint,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Divider(height: 1, color: c.border),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    key: const Key('text-studio-auto-compact-toggle'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => widget.actions.onUpdateParams(
                      p.copyWith(autoCompact: !p.autoCompact),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                l.textStudio_autoCompactToggle,
                                style: UiText.sans(
                                  11.5,
                                  weight: FontWeight.w600,
                                  color: c.ink,
                                ),
                              ),
                            ),
                            Text(
                              '${(p.autoCompactThreshold * 100).round()}%',
                              style: UiText.mono(10.5, color: c.muted),
                            ),
                            const SizedBox(width: 6),
                            UiSwitch(value: p.autoCompact),
                          ],
                        ),
                        Text(
                          l.textStudio_autoCompactHint,
                          style: UiText.sans(
                            10.5,
                            color: c.faint,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                _CompactNowButton(
                  key: const Key('text-studio-compact-now-btn'),
                  compacting: widget.data.compacting,
                  enabled:
                      !widget.data.generating &&
                      !widget.data.compacting &&
                      story.blocks.length >= 2 &&
                      widget.actions.onCompactNow != null,
                  onTap: () => widget.actions.onCompactNow?.call(),
                ),
              ],
            ),
          ),

          // 3. 全局行动建议配置
          _buildSuggestionsConfigCard(c, l),

          // 4. 上游采样参数手动覆盖（干净无 NAI 预设、无 Max Tokens）
          _InspectorCard(
            key: const Key('text-studio-third-party-sampling-card'),
            title: l.textStudio_thirdPartySamplingToggle,
            trailing: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.actions.onUpdateParams(
                p.copyWith(sendThirdPartySampling: !p.sendThirdPartySampling),
              ),
              child: UiSwitch(value: p.sendThirdPartySampling),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Text(
                  l.textStudio_thirdPartySamplingHint,
                  style: UiText.sans(10.5, color: c.faint, height: 1.45),
                ),
                if (p.sendThirdPartySampling) ...[
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _CustomPresetChip(
                        label: 'Temperature',
                        selected: p.sendTemperature,
                        onTap: () => widget.actions.onUpdateParams(
                          p.copyWith(sendTemperature: !p.sendTemperature),
                        ),
                      ),
                      _CustomPresetChip(
                        label: 'Top P',
                        selected: p.sendTopP,
                        onTap: () => widget.actions.onUpdateParams(
                          p.copyWith(sendTopP: !p.sendTopP),
                        ),
                      ),
                      _CustomPresetChip(
                        label: 'Stop',
                        selected: p.sendStopSequences,
                        onTap: () => widget.actions.onUpdateParams(
                          p.copyWith(sendStopSequences: !p.sendStopSequences),
                        ),
                      ),
                    ],
                  ),
                  if (p.sendTemperature)
                    _ParamSlider(
                      label: l.textStudio_temperature,
                      valueLabel: p.temperature.toStringAsFixed(2),
                      value: p.temperature,
                      min: 0.2,
                      max: 1.5,
                      step: 0.05,
                      onChanged: (v) => widget.actions.onUpdateParams(
                        p.copyWith(temperature: v),
                      ),
                    ),
                  if (p.sendTopP)
                    _ParamSlider(
                      label: l.textStudio_topP,
                      valueLabel: p.topP.toStringAsFixed(2),
                      value: p.topP,
                      min: 0.5,
                      max: 1.0,
                      step: 0.01,
                      onChanged: (v) =>
                          widget.actions.onUpdateParams(p.copyWith(topP: v)),
                    ),
                  if (p.sendStopSequences) ...[
                    Text(
                      l.textStudio_stopSequences,
                      style: UiText.sans(11, color: c.faint),
                    ),
                    TextStudioInputField(
                      controller: _stopCtrl,
                      mono: true,
                      onChanged: (v) => widget.actions.onUpdateParams(
                        p.copyWith(
                          stopSequences: v
                              .split(RegExp(r'[,，]'))
                              .map((e) => e.trim())
                              .where((e) => e.isNotEmpty)
                              .toList(),
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),

          // 4.5 世界书引擎 · 正则清洗 · 导演宏（默认折叠，零干扰）
          _buildLoreEngineConfigCard(c, story),
          _buildRegexRulesCard(c, story),
          _buildDirectorMacrosConfigCard(c),

          // 5. 接口与窗口信息卡
          _InspectorCard(
            title: l.textStudio_endpointWindow,
            trailing: Text(
              model.protocol,
              style: UiText.mono(10.5, color: c.accent),
            ),
            child: Text(
              '${model.displayName} · ${_fmtTok(model.contextLimit)} ctx\n${model.baseUrl ?? ''}',
              style: UiText.mono(11, color: c.muted, height: 1.55),
            ),
          ),
        ],
      );
    }

    // NovelAI 官方引擎原汁原味参数面板（不挂载第三方声场/视觉舞台等非官方演出系统）
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _InspectorCard(
          key: const Key('text-studio-nai-presets-card'),
          title: l.textStudio_samplingPresets,
          trailing: widget.actions.onSaveCustomPreset != null
              ? Tooltip(
                  message: l.textStudio_presetCompactHint,
                  child: _TinyAction(
                    label: '+ ${l.textStudio_saveAsPreset}',
                    accent: true,
                    onTap: () => _openSaveCurrentPresetDialog(p),
                  ),
                )
              : Text(
                  l.textStudio_presetCompactHint,
                  style: UiText.sans(11, color: c.faint),
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              _FullWidthPresetBar(
                selected: p.presetId,
                labels: {
                  'default': l.textStudio_presetDefault,
                  'creative': l.textStudio_presetCreative,
                  'strict_gm': l.textStudio_presetStrictGm,
                },
                onChanged: (id) {
                  final next = switch (id) {
                    'strict_gm' => TextGenerationParams.strictGm,
                    'creative' => TextGenerationParams.creative,
                    _ => TextGenerationParams.defaultPreset,
                  };
                  widget.actions.onUpdateParams(
                    next.copyWith(
                      stopSequences: p.stopSequences,
                      systemPrompt: p.systemPrompt,
                      systemPromptPrefix: p.systemPromptPrefix,
                      reasoningEffort: p.reasoningEffort,
                    ),
                  );
                },
              ),
              if (customPresets.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final cp in customPresets)
                      _CustomPresetChip(
                        label: cp.name,
                        selected: p.presetId == cp.id,
                        onTap: () => widget.actions.onUpdateParams(cp.params),
                      ),
                  ],
                ),
              _ParamSlider(
                label: l.textStudio_temperature,
                valueLabel: p.isDefaultPreset
                    ? l.textStudio_presetDefault
                    : p.temperature.toStringAsFixed(2),
                value: p.temperature,
                min: 0.2,
                max: 1.5,
                step: 0.05,
                onChanged: (v) => widget.actions.onUpdateParams(
                  p.copyWith(
                    presetId: p.isDefaultPreset ? 'custom' : p.presetId,
                    temperature: v,
                  ),
                ),
              ),
              _ParamSlider(
                label: l.textStudio_topP,
                valueLabel: p.isDefaultPreset
                    ? l.textStudio_presetDefault
                    : p.topP.toStringAsFixed(2),
                value: p.topP,
                min: 0.5,
                max: 1.0,
                step: 0.01,
                onChanged: (v) => widget.actions.onUpdateParams(
                  p.copyWith(
                    presetId: p.isDefaultPreset ? 'custom' : p.presetId,
                    topP: v,
                  ),
                ),
              ),
              Builder(
                builder: (_) {
                  final maxLimit = model.effectiveMaxOutputTokensLimit;
                  final clamped = p.maxTokens.clamp(80, maxLimit);
                  return _ParamSlider(
                    label: l.textStudio_maxTokens,
                    valueLabel: '$clamped tok',
                    value: clamped.toDouble(),
                    min: 80,
                    max: maxLimit.toDouble(),
                    step: 32,
                    onChanged: (v) => widget.actions.onUpdateParams(
                      p.copyWith(
                        maxTokens: ((v / 32).round() * 32).clamp(80, maxLimit),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        // 高级选项与提示词编排折叠卡片（NAI 官方引擎不展示组件工匠/行动建议/轻量正则等非官方加戏）
        Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  key: const Key('text-studio-advanced-toggle'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () =>
                      setState(() => _advancedExpanded = !_advancedExpanded),
                  child: Row(
                    children: [
                      Icon(
                        _advancedExpanded
                            ? Icons.keyboard_arrow_down
                            : Icons.keyboard_arrow_right,
                        size: 15,
                        color: c.muted,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          l.textStudio_advancedParams,
                          style: UiText.sans(
                            12,
                            weight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                      ),
                      if (!_advancedExpanded)
                        Text(
                          l.textStudio_defaultCollapsed,
                          style: UiText.sans(11, color: c.faint),
                        ),
                    ],
                  ),
                ),
              ),
              if (_advancedExpanded) ...[
                const SizedBox(height: 10),
                Text(
                  l.textStudio_systemPrompt,
                  style: UiText.sans(11, color: c.faint),
                ),
                const SizedBox(height: 4),
                TextStudioInputField(
                  controller: _sysCtrl,
                  minLines: 4,
                  maxLines: 12,
                  onChanged: (v) => widget.actions.onUpdateParams(
                    p.copyWith(systemPrompt: v),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l.textStudio_stopSequences,
                  style: UiText.sans(11, color: c.faint),
                ),
                const SizedBox(height: 4),
                TextStudioInputField(
                  controller: _stopCtrl,
                  mono: true,
                  onChanged: (v) => widget.actions.onUpdateParams(
                    p.copyWith(
                      stopSequences: v
                          .split(RegExp(r'[,，]'))
                          .map((e) => e.trim())
                          .where((e) => e.isNotEmpty)
                          .toList(),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        // 世界书引擎与接口窗口信息卡（对齐 NovelAI 官方 Lorebook 原生能力，不展示第三方正则清洗）
        _buildLoreEngineConfigCard(c, story),
        _InspectorCard(
          title: l.textStudio_endpointWindow,
          trailing: Text(
            l.textStudio_endpointQuota,
            style: UiText.mono(10.5, color: c.ok),
          ),
          child: Text(
            l.textStudio_endpointSummary,
            style: UiText.mono(11, color: c.muted, height: 1.55),
          ),
        ),
      ],
    );
  }

  Widget _buildLoreEngineConfigCard(UiColors c, TextStory story) {
    final update = widget.actions.onUpdateStoryLoreSettings;
    if (update == null) return const SizedBox.shrink();
    return Container(
      key: const Key('text-studio-lore-engine-card'),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () =>
                setState(() => _loreEngineExpanded = !_loreEngineExpanded),
            child: Row(
              children: [
                Icon(
                  _loreEngineExpanded
                      ? Icons.keyboard_arrow_down
                      : Icons.keyboard_arrow_right,
                  size: 15,
                  color: c.muted,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '世界书触发引擎',
                    style: UiText.sans(
                      12,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
                Text(
                  '${story.loreScanDepth}段 · ${story.loreTokenBudget > 0 ? '${story.loreTokenBudget}t' : '不限'}',
                  style: UiText.mono(10.5, color: c.faint),
                ),
              ],
            ),
          ),
          if (_loreEngineExpanded) ...[
            const SizedBox(height: 10),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () =>
                  update(recursiveScanning: !story.loreRecursiveScanning),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '级联递归扫描（最高 2 层）',
                          style: UiText.sans(
                            11.5,
                            weight: FontWeight.w500,
                            color: c.ink,
                          ),
                        ),
                        Text(
                          '命中词条内容可继续拉出关联词条',
                          style: UiText.sans(10.5, color: c.faint),
                        ),
                      ],
                    ),
                  ),
                  UiSwitch(value: story.loreRecursiveScanning),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _ParamSlider(
              label: '扫描深度（最近戏内段落）',
              valueLabel: '${story.loreScanDepth} 段',
              value: story.loreScanDepth.toDouble().clamp(2, 16),
              min: 2,
              max: 16,
              step: 1,
              onChanged: (v) => update(scanDepth: v.round()),
            ),
            const SizedBox(height: 8),
            Text('世界书 Token 预算上限', style: UiText.sans(11, color: c.faint)),
            const SizedBox(height: 5),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final b in const [0, 1024, 2048, 4096])
                  _CustomPresetChip(
                    label: b == 0 ? '不限' : '${b}t',
                    selected: story.loreTokenBudget == b,
                    onTap: () => update(tokenBudget: b),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRegexRulesCard(UiColors c, TextStory story) {
    if (widget.actions.onUpsertRegexRule == null) {
      return const SizedBox.shrink();
    }
    final rules = widget.data.regexRules
        .where((r) => r.appliesToStory(story.id))
        .toList();
    return Container(
      key: const Key('text-studio-regex-rules-card'),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _regexExpanded = !_regexExpanded),
            child: Row(
              children: [
                Icon(
                  _regexExpanded
                      ? Icons.keyboard_arrow_down
                      : Icons.keyboard_arrow_right,
                  size: 15,
                  color: c.muted,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '轻量正则清洗',
                    style: UiText.sans(
                      12,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
                Text(
                  '${rules.where((r) => r.enabled).length}/${rules.length}',
                  style: UiText.mono(10.5, color: c.faint),
                ),
              ],
            ),
          ),
          if (_regexExpanded) ...[
            const SizedBox(height: 8),
            Text(
              '隐藏残留 XML 标签或清洗杂音；渲染层规则绝不修改原始存档正文。',
              style: UiText.sans(10.5, color: c.faint, height: 1.45),
            ),
            const SizedBox(height: 8),
            for (final r in rules)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
                decoration: BoxDecoration(
                  color: c.control.withValues(alpha: .55),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: c.border),
                ),
                child: Row(
                  spacing: 6,
                  children: [
                    GestureDetector(
                      onTap: () => widget.actions.onToggleRegexRule?.call(r.id),
                      child: UiSwitch(value: r.enabled),
                    ),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _openRegexRuleDialog(editing: r),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                11.5,
                                weight: FontWeight.w500,
                                color: c.ink,
                              ),
                            ),
                            Text(
                              '${r.stage == TextRegexStage.displayOnly ? '渲染隐藏' : '落盘清洗'} · /${r.pattern}/',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.mono(10, color: c.faint),
                            ),
                          ],
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () => widget.actions.onDeleteRegexRule?.call(r.id),
                      child: Icon(Icons.close, size: 13, color: c.muted),
                    ),
                  ],
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: _OutlinedMiniButton(
                icon: Icons.add,
                label: '新增规则',
                onTap: () => _openRegexRuleDialog(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDirectorMacrosConfigCard(UiColors c) {
    if (widget.actions.onUpsertDirectorMacro == null) {
      return const SizedBox.shrink();
    }
    final macros = widget.data.directorMacros;
    return Container(
      key: const Key('text-studio-director-macros-card'),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _macrosExpanded = !_macrosExpanded),
            child: Row(
              children: [
                Icon(
                  _macrosExpanded
                      ? Icons.keyboard_arrow_down
                      : Icons.keyboard_arrow_right,
                  size: 15,
                  color: c.muted,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '快捷导演宏（幕后模式）',
                    style: UiText.sans(
                      12,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
                Text(
                  '${macros.length}',
                  style: UiText.mono(10.5, color: c.faint),
                ),
              ],
            ),
          ),
          if (_macrosExpanded) ...[
            const SizedBox(height: 8),
            for (final m in macros)
              Container(
                margin: const EdgeInsets.only(bottom: 5),
                padding: const EdgeInsets.fromLTRB(8, 5, 6, 5),
                decoration: BoxDecoration(
                  color: c.control.withValues(alpha: .55),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: c.border),
                ),
                child: Row(
                  spacing: 6,
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _openDirectorMacroDialog(editing: m),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              m.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                11.5,
                                weight: FontWeight.w500,
                                color: c.ink,
                              ),
                            ),
                            Text(
                              '${m.autoSubmit ? '点击直发' : '填入微调'} · ${m.instruction}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(10, color: c.faint),
                            ),
                          ],
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () =>
                          widget.actions.onDeleteDirectorMacro?.call(m.id),
                      child: Icon(Icons.close, size: 13, color: c.muted),
                    ),
                  ],
                ),
              ),
            Row(
              spacing: 6,
              children: [
                _OutlinedMiniButton(
                  icon: Icons.add,
                  label: '新增宏',
                  onTap: () => _openDirectorMacroDialog(),
                ),
                if (widget.actions.onResetDirectorMacros != null)
                  _TinyAction(
                    label: '恢复默认',
                    onTap: widget.actions.onResetDirectorMacros!,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _FullWidthInspectorTabs extends StatelessWidget {
  const _FullWidthInspectorTabs({
    required this.selected,
    required this.memoryLabel,
    required this.loreLabel,
    required this.loreCount,
    required this.paramsLabel,
    required this.onSelect,
  });

  final int selected;
  final String memoryLabel;
  final String loreLabel;
  final int loreCount;
  final String paramsLabel;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    Widget tabButton(int idx, Widget child) {
      final active = selected == idx;
      return Expanded(
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onSelect(idx),
            child: Container(
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? c.raised : Colors.transparent,
                borderRadius: BorderRadius.circular(5),
                boxShadow: active
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: c.dark ? .35 : .08,
                          ),
                          blurRadius: 2,
                          offset: const Offset(0, 1),
                        ),
                      ]
                    : null,
              ),
              child: child,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: c.control,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        spacing: 2,
        children: [
          tabButton(
            0,
            Text(
              memoryLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(
                12,
                weight: selected == 0 ? FontWeight.w600 : FontWeight.w500,
                color: selected == 0 ? c.ink : c.muted,
              ),
            ),
          ),
          tabButton(
            1,
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Text(
                  loreLabel,
                  maxLines: 1,
                  style: UiText.sans(
                    12,
                    weight: selected == 1 ? FontWeight.w600 : FontWeight.w500,
                    color: selected == 1 ? c.ink : c.muted,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 0.5,
                  ),
                  decoration: BoxDecoration(
                    color: c.control,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: c.border),
                  ),
                  child: Text(
                    '$loreCount',
                    style: UiText.mono(
                      10,
                      weight: FontWeight.w600,
                      color: selected == 1 ? c.ink : c.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          tabButton(
            2,
            Text(
              paramsLabel,
              maxLines: 1,
              style: UiText.sans(
                12,
                weight: selected == 2 ? FontWeight.w600 : FontWeight.w500,
                color: selected == 2 ? c.ink : c.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FullWidthPresetBar extends StatelessWidget {
  const _FullWidthPresetBar({
    required this.selected,
    required this.labels,
    required this.onChanged,
  });

  final String selected;
  final Map<String, String> labels;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: c.control,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        spacing: 2,
        children: [
          for (final entry in labels.entries)
            Expanded(
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(entry.key),
                  child: Container(
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected == entry.key
                          ? c.raised
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(5),
                      boxShadow: selected == entry.key
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: c.dark ? .35 : .08,
                                ),
                                blurRadius: 2,
                                offset: const Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(
                      entry.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        11.5,
                        weight: selected == entry.key
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: selected == entry.key ? c.ink : c.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LoreCard extends StatefulWidget {
  const _LoreCard({
    super.key,
    required this.entry,
    this.sharedGroupName,
    this.availableCategories = LorebookCategories.defaultCategories,
    this.categoryIcons = const {},
    this.showCategoryTag = true,
    this.isOfficialNai = false,
    required this.triggered,
    this.hitItem,
    this.skippedItem,
    required this.expanded,
    required this.onToggleExpand,
    this.onPickIcon,
    this.onOpenAdvanced,
    this.onConvertToPersona,
    required this.onToggleEnabled,
    required this.onUpdate,
    required this.onDelete,
  });

  final TextLorebookEntry entry;
  final String? sharedGroupName;
  final List<String> availableCategories;
  final Map<String, String> categoryIcons;
  final bool showCategoryTag;
  final bool isOfficialNai;
  final bool triggered;
  final LorebookTriggeredItem? hitItem;
  final LorebookSkippedItem? skippedItem;
  final bool expanded;
  final VoidCallback onToggleExpand;
  final VoidCallback? onPickIcon;
  final VoidCallback? onOpenAdvanced;
  final VoidCallback? onConvertToPersona;
  final VoidCallback onToggleEnabled;
  final ValueChanged<TextLorebookEntry> onUpdate;
  final VoidCallback onDelete;

  @override
  State<_LoreCard> createState() => _LoreCardState();
}

class _LoreCardState extends State<_LoreCard> {
  late final TextEditingController _contentCtrl;
  late final TextEditingController _keysCtrl;
  late final TextEditingController _newCatCtrl;
  bool _addingCat = false;

  @override
  void initState() {
    super.initState();
    _contentCtrl = TextEditingController(text: widget.entry.content);
    _keysCtrl = TextEditingController(text: widget.entry.keys.join(', '));
    _newCatCtrl = TextEditingController();
  }

  @override
  void didUpdateWidget(covariant _LoreCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id ||
        oldWidget.entry.content != widget.entry.content) {
      if (_contentCtrl.text != widget.entry.content) {
        _contentCtrl.text = widget.entry.content;
      }
    }
    final nextKeys = widget.entry.keys.join(', ');
    if (oldWidget.entry.id != widget.entry.id ||
        oldWidget.entry.keys.join(', ') != nextKeys) {
      if (_keysCtrl.text != nextKeys) {
        _keysCtrl.text = nextKeys;
      }
    }
    if (!widget.expanded && _addingCat) {
      _addingCat = false;
      _newCatCtrl.clear();
    }
  }

  @override
  void dispose() {
    _contentCtrl.dispose();
    _keysCtrl.dispose();
    _newCatCtrl.dispose();
    super.dispose();
  }

  void _commitInlineCategory() {
    final norm = LorebookCategories.normalize(_newCatCtrl.text);
    setState(() {
      _addingCat = false;
      _newCatCtrl.clear();
    });
    if (norm.isNotEmpty) {
      widget.onUpdate(widget.entry.copyWith(category: norm));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final e = widget.entry;
    final isActive =
        e.enabled &&
        (widget.triggered ||
            widget.hitItem != null ||
            e.triggerMode == LorebookTriggerMode.constant);
    final iconColor = lorebookEntryIconColor(c, e, triggered: isActive);
    final statusBadgeText = widget.hitItem != null
        ? lorebookHitReasonLabel(widget.hitItem!)
        : (widget.skippedItem != null
              ? lorebookSkipReasonLabel(widget.skippedItem!)
              : (e.triggerMode == LorebookTriggerMode.constant
                    ? '常驻'
                    : (!widget.isOfficialNai &&
                              e.triggerMode == LorebookTriggerMode.manual
                          ? '手动'
                          : null)));
    final specialDotColor = lorebookSpecialBadgeDotColor(
      c,
      e,
      hit: widget.hitItem,
      skipped: widget.skippedItem,
    );
    final catChoices = [
      ...LorebookCategories.normalizeList(widget.availableCategories),
      if (e.category.isNotEmpty &&
          !widget.availableCategories.contains(e.category))
        e.category,
    ];
    final triggerChoices = widget.isOfficialNai
        ? const [LorebookTriggerMode.keyword, LorebookTriggerMode.constant]
        : LorebookTriggerMode.values;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      padding: EdgeInsets.symmetric(
        horizontal: 9,
        vertical: widget.expanded ? 9 : 6.5,
      ),
      decoration: BoxDecoration(
        color: widget.expanded ? c.card : c.card.withValues(alpha: .72),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: widget.expanded ? c.strong : c.border.withValues(alpha: .85),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 7,
        children: [
          // 极简 1 行收起态：统一单色明暗图标 + 标题 + 去噪微标签（仅特殊机制留低饱和微点）+ token + 克制开关
          InkWell(
            onTap: widget.onToggleExpand,
            borderRadius: BorderRadius.circular(4),
            child: Row(
              spacing: 6,
              children: [
                Builder(
                  builder: (_) {
                    final resolvedIcon = LorebookCategories.resolveEntryIcon(
                      e,
                      categoryIcons: widget.categoryIcons,
                    );
                    final glyph = UiBlockIcon(
                      resolvedIcon,
                      size: 14,
                      color: iconColor,
                    );
                    if (!widget.expanded || widget.onPickIcon == null) {
                      return glyph;
                    }
                    return Tooltip(
                      message: '点击更换词条图标',
                      child: InkWell(
                        key: Key('lore-card-icon-btn-${e.id}'),
                        onTap: widget.onPickIcon,
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.all(1.5),
                          child: glyph,
                        ),
                      ),
                    );
                  },
                ),
                Expanded(
                  child: Row(
                    spacing: 5,
                    children: [
                      Flexible(
                        child: Text(
                          e.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(
                            12,
                            weight: isActive
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: isActive ? c.ink : c.muted,
                          ),
                        ),
                      ),
                      if (widget.showCategoryTag && e.category.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4.5,
                            vertical: 0.5,
                          ),
                          decoration: BoxDecoration(
                            color: c.control,
                            borderRadius: BorderRadius.circular(3.5),
                          ),
                          child: Text(
                            e.category,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(9.5, color: c.muted),
                          ),
                        ),
                      if (statusBadgeText != null)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 96),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5.5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: specialDotColor != null
                                  ? specialDotColor.withValues(alpha: .08)
                                  : c.control,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: specialDotColor != null
                                    ? specialDotColor.withValues(alpha: .26)
                                    : c.border,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 4,
                              children: [
                                if (specialDotColor != null)
                                  Container(
                                    width: 4.5,
                                    height: 4.5,
                                    decoration: BoxDecoration(
                                      color: specialDotColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                Flexible(
                                  child: Text(
                                    statusBadgeText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: UiText.sans(
                                      9.5,
                                      weight: FontWeight.w500,
                                      color: specialDotColor != null
                                          ? Color.lerp(
                                              c.muted,
                                              specialDotColor,
                                              0.42,
                                            )
                                          : c.muted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (widget.sharedGroupName != null)
                        Tooltip(
                          message: '设定包：${widget.sharedGroupName}',
                          child: TextCodexIcon.worldProject(
                            size: 11.5,
                            color: c.faint,
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  '${e.estimatedTokens}t',
                  style: UiText.mono(10, color: c.faint),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onToggleEnabled,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: _CompactMonoToggle(value: e.enabled),
                  ),
                ),
              ],
            ),
          ),
          if (widget.expanded) ...[
            // 就地快速改分类（单行横向滚轮 + 两端渐隐，+ 新分类固守右侧不折行）
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 5,
              children: [
                Row(
                  spacing: 4,
                  children: [
                    Expanded(
                      child: _SuggestionStrip(
                        key: Key('lore-card-categories-rail-${e.id}'),
                        maskKey: null,
                        child: Row(
                          spacing: 4,
                          children: [
                            _InlineMiniTag(
                              label: '未分类',
                              selected: e.category.isEmpty,
                              onTap: () => widget.onUpdate(
                                e.copyWith(
                                  category: LorebookCategories.uncategorized,
                                ),
                              ),
                            ),
                            for (final cat in catChoices)
                              _InlineMiniTag(
                                label: cat,
                                selected: e.category == cat,
                                onTap: () =>
                                    widget.onUpdate(e.copyWith(category: cat)),
                              ),
                          ],
                        ),
                      ),
                    ),
                    _InlineMiniTag(
                      label: '+ 新分类',
                      selected: _addingCat,
                      onTap: () => setState(() => _addingCat = !_addingCat),
                    ),
                  ],
                ),
                if (_addingCat)
                  Row(
                    spacing: 5,
                    children: [
                      Expanded(
                        child: TextStudioInputField(
                          controller: _newCatCtrl,
                          hint: '输入新分类名，回车应用',
                          autofocus: true,
                          onSubmitted: (_) => _commitInlineCategory(),
                        ),
                      ),
                      _TinyAction(
                        label: '添加',
                        accent: true,
                        onTap: _commitInlineCategory,
                      ),
                    ],
                  ),
              ],
            ),
            // 就地快速切触发模式
            Row(
              spacing: 4,
              children: [
                for (final mode in triggerChoices)
                  _InlineMiniTag(
                    label: lorebookTriggerModeLabel(mode),
                    selected: e.triggerMode == mode,
                    onTap: () => widget.onUpdate(e.copyWith(triggerMode: mode)),
                  ),
              ],
            ),
            if (e.triggerMode == LorebookTriggerMode.keyword)
              TextStudioInputField(
                controller: _keysCtrl,
                hint: '触发关键词（逗号分隔）',
                onChanged: (v) => widget.onUpdate(
                  e.copyWith(
                    keys: v
                        .split(RegExp(r'[,，]'))
                        .map((s) => s.trim())
                        .where((s) => s.isNotEmpty)
                        .toList(),
                  ),
                ),
              ),
            TextStudioInputField(
              controller: _contentCtrl,
              minLines: 6,
              maxLines: 22,
              onChanged: (v) => widget.onUpdate(e.copyWith(content: v)),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 6,
              children: [
                if (widget.onConvertToPersona != null)
                  _TinyAction(
                    label: '转为角色档案',
                    onTap: widget.onConvertToPersona!,
                  ),
                if (widget.onOpenAdvanced != null)
                  _TinyAction(
                    label: widget.isOfficialNai ? '高级选项' : '高级触发',
                    accent: true,
                    onTap: widget.onOpenAdvanced!,
                  ),
                _TinyAction(
                  label: context.l10n.common_delete,
                  onTap: widget.onDelete,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
