part of 'text_studio_widgets.dart';

/// 左侧：本地故事库侧栏（262px，支持工作区文件夹树与拖拽收纳）。
class TextStudioStorySidebar extends StatefulWidget {
  const TextStudioStorySidebar({
    super.key,
    required this.data,
    required this.actions,
    required this.onOpenNewStory,
    this.onOpenNewStoryInFolder,
    this.onModalOverlayChanged,
    this.width = TextReadingPrefs.defaultLeftSidebarWidth,
  });

  final TextStudioViewData data;
  final TextStudioActions actions;
  final VoidCallback onOpenNewStory;
  final ValueChanged<String?>? onOpenNewStoryInFolder;
  final ValueChanged<bool>? onModalOverlayChanged;
  final double width;

  @override
  State<TextStudioStorySidebar> createState() => _TextStudioStorySidebarState();
}

enum _StoryFilter { all, adventure, story }

class _TextStudioStorySidebarState extends State<TextStudioStorySidebar> {
  final _searchController = TextEditingController();
  bool _showQuery = false;
  Widget _rpRail(BuildContext context) {
    final c = context.ui, l = context.l10n, a = widget.actions;
    final quick = widget.data.availableModels.any(
      (model) => !model.isOfficialNai,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 45,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          child: WindowHeaderDragSurface(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11),
              child: Row(
                children: [
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    color: c.ink,
                    tooltip: l.wlGames,
                    onTap: a.onOpenGames,
                    children: [
                      const UiGlyph(UiGlyphs.chevronLeft, size: 13),
                      Text(l.wlRP),
                    ],
                  ),
                  const Spacer(),
                  UiIconBox(
                    key: const Key('text-studio-new-story'),
                    glyph: UiGlyphs.plus,
                    tooltip: quick ? l.wlNewAdventure : l.textStudio_newStory,
                    onTap: !quick
                        ? widget.onOpenNewStory
                        : () => a.onCreateStory(
                            mode: TextStoryMode.adventure,
                            engine: TextStoryEngine.thirdParty,
                            title: l.wlNewAdventure,
                            opening: '',
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(17, 9, 10, 5),
          child: Row(
            spacing: 3,
            children: [
              Expanded(
                child: Text(
                  l.wlArchives,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    12,
                    color: c.muted,
                    weight: FontWeight.w500,
                  ),
                ),
              ),
              UiIconBox(
                glyph: UiGlyphs.search,
                tooltip: l.textStudio_searchStories,
                size: 27,
                tone: _showQuery ? UiIconBoxTone.on : UiIconBoxTone.plain,
                onTap: () {
                  setState(() {
                    _showQuery = !_showQuery;
                    if (!_showQuery) _searchController.clear();
                  });
                  if (_showQuery) _searchFocus.requestFocus();
                },
              ),
              if (a.onCreateFolder != null)
                UiIconBox(
                  key: const Key('text-studio-new-folder'),
                  glyph: UiGlyphs.folderPlus,
                  tooltip: l.rpNewFolder,
                  onTap: _openCreateFolderDialog,
                  size: 27,
                ),
              UiAnchoredMenu(
                items: [
                  UiMenuItem(
                    label: l.textStudio_newStoryTitle,
                    glyph: UiGlyphs.pencil,
                    onTap: widget.onOpenNewStory,
                  ),
                  UiMenuItem(
                    key: const Key('text-studio-import-story'),
                    label: l.rpImportStory,
                    subtitle: l.rpImportStoryHint,
                    wrapSubtitle: true,
                    glyph: UiGlyphs.upload,
                    onTap: a.onImportStory,
                  ),
                  UiMenuItem(
                    label: l.textStudio_exportStory,
                    glyph: UiGlyphs.download,
                    enabled: widget.data.activeStory != null,
                    onTap: a.onExportStory,
                  ),
                ],
                trigger: (open) => UiIconBox(
                  key: const Key('rp-archive-actions'),
                  glyph: UiGlyphs.more,
                  tooltip: l.ag_more,
                  onTap: open,
                  size: 27,
                ),
              ),
            ],
          ),
        ),
        if (_showQuery)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: UiSearchField(
              value: _searchController.text,
              hint: l.textStudio_searchStories,
              focusNode: _searchFocus,
              height: 30,
              debounce: Duration.zero,
              onChanged: (value) =>
                  setState(() => _searchController.text = value),
            ),
          ),
      ],
    );
  }

  final _searchFocus = FocusNode();
  _StoryFilter _filter = _StoryFilter.all;
  String? _draggingStoryId;

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  TextStory? _storyById(String id) {
    for (final s in widget.data.stories) {
      if (s.id == id) return s;
    }
    return null;
  }

  Future<void> _openCreateFolderDialog() async {
    final onCreate = widget.actions.onCreateFolder;
    if (onCreate == null) return;
    widget.onModalOverlayChanged?.call(true);
    try {
      final res = await showDialog<StoryFolderEditResult>(
        context: context,
        builder: (_) => const TextStudioFolderDialog(),
      );
      if (res != null && res.name.trim().isNotEmpty) {
        onCreate(name: res.name.trim(), iconName: res.iconName);
      }
    } finally {
      widget.onModalOverlayChanged?.call(false);
    }
  }

  Future<void> _openEditFolderDialog(TextStoryFolder folder) async {
    final onUpdate = widget.actions.onUpdateFolder;
    if (onUpdate == null) return;
    widget.onModalOverlayChanged?.call(true);
    try {
      final res = await showDialog<StoryFolderEditResult>(
        context: context,
        builder: (_) => TextStudioFolderDialog(initial: folder),
      );
      if (res != null && res.name.trim().isNotEmpty) {
        onUpdate(
          folder.id,
          name: res.name.trim(),
          iconName: res.iconName,
          clearIconName: res.iconName == null,
        );
      }
    } finally {
      widget.onModalOverlayChanged?.call(false);
    }
  }

  Widget _buildStoryItem(TextStory story, List<TextStoryFolder> folders) {
    final c = context.ui;
    final active = story.id == widget.data.activeStory?.id;
    final isAdv = story.mode == TextStoryMode.adventure;
    final modelOpt = resolveModelOptionForStory(
      story,
      widget.data.availableModels,
    );
    final minimalNaiCard =
        widget.data.workbenchScope ==
        TextStudioWorkbenchScope.officialNaiStoryOnly;
    final item = _StoryListItem(
      story: story,
      modelOption: modelOpt,
      active: active,
      isAdventure: isAdv,
      rp: widget.data.workbenchScope == TextStudioWorkbenchScope.adventureOnly,
      minimalNaiStoryCard: minimalNaiCard,
      folders: folders,
      onTap: () => widget.actions.onSelectStory(story.id),
      onDelete: () => widget.actions.onDeleteStory(story.id),
      onMoveToFolder: widget.actions.onMoveStoryToFolder == null
          ? null
          : (folderId) =>
                widget.actions.onMoveStoryToFolder!(story.id, folderId),
    );
    if (widget.actions.onMoveStoryToFolder == null) return item;
    return Draggable<String>(
      key: Key('text-studio-story-draggable-${story.id}'),
      data: story.id,
      maxSimultaneousDrags: 1,
      onDragStarted: () => setState(() => _draggingStoryId = story.id),
      onDragEnd: (_) {
        if (mounted && _draggingStoryId == story.id) {
          setState(() => _draggingStoryId = null);
        }
      },
      onDraggableCanceled: (_, _) {
        if (mounted && _draggingStoryId == story.id) {
          setState(() => _draggingStoryId = null);
        }
      },
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 210),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: c.raised.withValues(alpha: .95),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c.accent),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: c.dark ? .45 : .14),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Icon(Icons.drag_indicator_rounded, size: 13, color: c.accent),
              Flexible(
                child: Text(
                  story.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(12, weight: FontWeight.w600, color: c.ink),
                ),
              ),
            ],
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.32, child: item),
      child: item,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final scope = widget.data.workbenchScope;
    final isNaiStoryShelf =
        scope == TextStudioWorkbenchScope.officialNaiStoryOnly;
    final rp = scope == TextStudioWorkbenchScope.adventureOnly;
    final showFilterChips = scope == TextStudioWorkbenchScope.all;
    final q = _searchController.text.trim().toLowerCase();
    final isFiltering =
        q.isNotEmpty || (showFilterChips && _filter != _StoryFilter.all);
    final filtered = widget.data.stories.where((s) {
      if (showFilterChips &&
          _filter == _StoryFilter.adventure &&
          s.mode != TextStoryMode.adventure) {
        return false;
      }
      if (showFilterChips &&
          _filter == _StoryFilter.story &&
          s.mode != TextStoryMode.story) {
        return false;
      }
      if (q.isNotEmpty &&
          !s.title.toLowerCase().contains(q) &&
          !s.excerpt.toLowerCase().contains(q) &&
          !s.tags.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();

    final folders = [...widget.data.folders]
      ..sort((a, b) {
        final cmp = a.order.compareTo(b.order);
        return cmp != 0 ? cmp : a.createdAt.compareTo(b.createdAt);
      });
    final validFolderIds = {for (final f in folders) f.id};
    final storiesByFolder = <String, List<TextStory>>{
      for (final f in folders) f.id: <TextStory>[],
    };
    final rootStories = <TextStory>[];
    for (final s in filtered) {
      final fid = s.folderId;
      if (fid != null && validFolderIds.contains(fid)) {
        storiesByFolder[fid]!.add(s);
      } else {
        rootStories.add(s);
      }
    }
    final draggingFolderedStory =
        _draggingStoryId != null &&
        _storyById(_draggingStoryId!)?.folderId != null;

    return Container(
      key: const Key('text-studio-story-sidebar'),
      width: widget.width,
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(right: BorderSide(color: c.border)),
      ),
      child: Column(
        children: [
          // 写作工坊 · NAI 续写专属顶部：与 Pi 左侧栏完全同高同位的 `[ Pi 写作 | NAI 续写 ]` 胶囊
          if (isNaiStoryShelf && widget.actions.onSwitchToWritingPi != null)
            Container(
              height: 46,
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.border)),
              ),
              child: WindowHeaderDragSurface(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Center(
                    child: WritingEngineSwitchPill(
                      mode: WritingEngineMode.nai,
                      onSelect: (m) {
                        if (m == WritingEngineMode.pi) {
                          widget.actions.onSwitchToWritingPi?.call();
                        }
                      },
                    ),
                  ),
                ),
              ),
            ),

          if (rp)
            _rpRail(context)
          else ...[
            // 顶栏（互动冒险 44px 与中栏 1px 细线对齐；NAI 续写紧承切换胶囊 40px 极简工具条）
            Container(
              height: isNaiStoryShelf ? 40 : 44,
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.border)),
              ),
              child: WindowHeaderDragSurface(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Text(
                        isNaiStoryShelf
                            ? 'NAI 续写'
                            : (scope == TextStudioWorkbenchScope.adventureOnly
                                  ? '互动冒险'
                                  : l.textStudio_localStories),
                        style: UiText.sans(
                          13,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: c.control,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '${widget.data.stories.length}',
                          style: UiText.mono(11, color: c.muted),
                        ),
                      ),
                      const Spacer(),
                      if (widget.actions.onCreateFolder != null) ...[
                        _IconGhostButton(
                          key: const Key('text-studio-new-folder'),
                          icon: Icons.create_new_folder_outlined,
                          tooltip: isNaiStoryShelf ? '新建书架文件夹' : '新建故事文件夹',
                          onTap: _openCreateFolderDialog,
                        ),
                        const SizedBox(width: 2),
                      ],
                      _IconGhostButton(
                        key: const Key('text-studio-import-story'),
                        icon: Icons.file_download_outlined,
                        tooltip: l.rpImportStory,
                        onTap: widget.actions.onImportStory,
                      ),
                      const SizedBox(width: 4),
                      _OutlinedMiniButton(
                        key: const Key('text-studio-new-story'),
                        icon: Icons.add,
                        label: l.textStudio_newStory,
                        onTap: widget.onOpenNewStory,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // 搜索 +（仅兼容模式保留）类型筛选
            Container(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListenableBuilder(
                    listenable: _searchFocus,
                    builder: (context, _) {
                      final focused = _searchFocus.hasFocus;
                      return Container(
                        height: 32,
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                        decoration: BoxDecoration(
                          color: focused ? c.bg : c.control,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: focused ? c.accent : Colors.transparent,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.search, size: 14, color: c.faint),
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextField(
                                controller: _searchController,
                                focusNode: _searchFocus,
                                onChanged: (_) => setState(() {}),
                                style: UiText.sans(12, color: c.ink),
                                decoration: uiBareDecoration(
                                  hintText: isNaiStoryShelf
                                      ? '搜索续写书名或标签…'
                                      : l.textStudio_searchStories,
                                  hintStyle: UiText.sans(12, color: c.faint),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  if (showFilterChips) ...[
                    const SizedBox(height: 8),
                    Row(
                      spacing: 4,
                      children: [
                        _FilterChipPill(
                          label: l.textStudio_filterAll,
                          selected: _filter == _StoryFilter.all,
                          onTap: () =>
                              setState(() => _filter = _StoryFilter.all),
                        ),
                        _FilterChipPill(
                          label: l.textStudio_modeAdventure,
                          selected: _filter == _StoryFilter.adventure,
                          onTap: () =>
                              setState(() => _filter = _StoryFilter.adventure),
                        ),
                        _FilterChipPill(
                          label: l.textStudio_modeStory,
                          selected: _filter == _StoryFilter.story,
                          onTap: () =>
                              setState(() => _filter = _StoryFilter.story),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
          // 故事列表（支持 Harness 风格工作区文件夹树 + 拖拽收纳）
          Expanded(
            child: filtered.isEmpty && (folders.isEmpty || isFiltering)
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        l.textStudio_emptyStories,
                        textAlign: TextAlign.center,
                        style: UiText.sans(12, color: c.faint),
                      ),
                    ),
                  )
                : folders.isEmpty
                ? ListView.separated(
                    padding: const EdgeInsets.all(8),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 3),
                    itemBuilder: (context, index) =>
                        _buildStoryItem(filtered[index], folders),
                  )
                : ListView(
                    padding: const EdgeInsets.all(8),
                    children: [
                      for (final folder in folders)
                        if (!isFiltering ||
                            (storiesByFolder[folder.id]?.isNotEmpty ?? false))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: _StoryFolderSection(
                              folder: folder,
                              stories: storiesByFolder[folder.id] ?? const [],
                              expanded: isFiltering || !folder.collapsed,
                              isFiltering: isFiltering,
                              storyById: _storyById,
                              buildStory: (s) => _buildStoryItem(s, folders),
                              onToggleCollapsed: () =>
                                  widget.actions.onUpdateFolder?.call(
                                    folder.id,
                                    collapsed: !folder.collapsed,
                                  ),
                              onAcceptStory: (storyId) {
                                widget.actions.onMoveStoryToFolder?.call(
                                  storyId,
                                  folder.id,
                                );
                                if (folder.collapsed) {
                                  widget.actions.onUpdateFolder?.call(
                                    folder.id,
                                    collapsed: false,
                                  );
                                }
                              },
                              onCreateStoryInFolder:
                                  widget.onOpenNewStoryInFolder != null
                                  ? () => widget.onOpenNewStoryInFolder!(
                                      folder.id,
                                    )
                                  : null,
                              onEditFolder:
                                  widget.actions.onUpdateFolder != null
                                  ? () => _openEditFolderDialog(folder)
                                  : null,
                              onDeleteFolder:
                                  widget.actions.onDeleteFolder != null
                                  ? () => widget.actions.onDeleteFolder!(
                                      folder.id,
                                    )
                                  : null,
                            ),
                          ),
                      DragTarget<String>(
                        onWillAcceptWithDetails: (d) =>
                            _storyById(d.data)?.folderId != null,
                        onAcceptWithDetails: (d) => widget
                            .actions
                            .onMoveStoryToFolder
                            ?.call(d.data, null),
                        builder: (context, candidates, _) {
                          final hovering = candidates.isNotEmpty;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (draggingFolderedStory)
                                AnimatedContainer(
                                  key: const Key('text-studio-root-drop-zone'),
                                  duration: const Duration(milliseconds: 120),
                                  margin: const EdgeInsets.only(
                                    top: 2,
                                    bottom: 6,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: hovering
                                        ? c.accent.withValues(alpha: .14)
                                        : c.control.withValues(alpha: .55),
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(
                                      color: hovering ? c.accent : c.border,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    spacing: 5,
                                    children: [
                                      Icon(
                                        Icons.drive_file_move_rtl_outlined,
                                        size: 13,
                                        color: hovering ? c.accent : c.muted,
                                      ),
                                      Text(
                                        '拖到此处移出文件夹',
                                        style: UiText.sans(
                                          11,
                                          weight: FontWeight.w500,
                                          color: hovering ? c.accent : c.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else if (rootStories.isNotEmpty)
                                Container(
                                  height: 1,
                                  margin: const EdgeInsets.fromLTRB(4, 4, 4, 7),
                                  color: c.border.withValues(alpha: .65),
                                ),
                              for (var i = 0; i < rootStories.length; i++) ...[
                                if (i > 0) const SizedBox(height: 3),
                                _buildStoryItem(rootStories[i], folders),
                              ],
                              if (rootStories.isEmpty && !draggingFolderedStory)
                                const SizedBox(height: 24),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
          ),

          if (rp && widget.actions.onOpenWorkshop != null)
            Padding(
              padding: const EdgeInsets.all(10),
              child: UiBtn(
                expand: true,
                tone: UiBtnTone.ghost,
                size: UiBtnSize.large,
                onTap: widget.actions.onOpenWorkshop,
                children: [
                  const UiGlyph(UiGlyphs.wrench),
                  Text(l.gwWorkshop),
                  const Spacer(),
                  const UiGlyph(UiGlyphs.arrowRight),
                ],
              ),
            )
          else if (!rp)
            Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.border)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: c.faint,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    l.textStudio_localArchive,
                    style: UiText.sans(11, color: c.faint),
                  ),
                  const Spacer(),
                  _HoverUnderlineTextButton(
                    label: l.textStudio_exportStory,
                    onTap: widget.data.activeStory == null
                        ? null
                        : widget.actions.onExportStory,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _StoryFolderSection extends StatefulWidget {
  const _StoryFolderSection({
    required this.folder,
    required this.stories,
    required this.expanded,
    required this.isFiltering,
    required this.storyById,
    required this.buildStory,
    required this.onToggleCollapsed,
    required this.onAcceptStory,
    this.onCreateStoryInFolder,
    this.onEditFolder,
    this.onDeleteFolder,
  });

  final TextStoryFolder folder;
  final List<TextStory> stories;
  final bool expanded;
  final bool isFiltering;
  final TextStory? Function(String id) storyById;
  final Widget Function(TextStory story) buildStory;
  final VoidCallback onToggleCollapsed;
  final ValueChanged<String> onAcceptStory;
  final VoidCallback? onCreateStoryInFolder;
  final VoidCallback? onEditFolder;
  final VoidCallback? onDeleteFolder;

  @override
  State<_StoryFolderSection> createState() => _StoryFolderSectionState();
}

class _StoryFolderSectionState extends State<_StoryFolderSection> {
  var _headerHover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final folder = widget.folder;
    final hasCustomIcon =
        folder.iconName != null && folder.iconName!.trim().isNotEmpty;

    return DragTarget<String>(
      key: Key('text-studio-folder-${folder.id}'),
      onWillAcceptWithDetails: (d) =>
          widget.storyById(d.data)?.folderId != folder.id,
      onAcceptWithDetails: (d) => widget.onAcceptStory(d.data),
      builder: (context, candidates, _) {
        final isDragOver = candidates.isNotEmpty;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _headerHover = true),
              onExit: (_) => setState(() => _headerHover = false),
              child: GestureDetector(
                key: Key('text-studio-folder-header-${folder.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: widget.onToggleCollapsed,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 110),
                  padding: const EdgeInsets.fromLTRB(5, 5, 6, 5),
                  decoration: BoxDecoration(
                    color: isDragOver
                        ? c.accent.withValues(alpha: .15)
                        : (_headerHover
                              ? c.hover.withValues(alpha: .65)
                              : Colors.transparent),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: isDragOver ? c.accent : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    spacing: 4,
                    children: [
                      Icon(
                        widget.expanded
                            ? Icons.keyboard_arrow_down_rounded
                            : Icons.keyboard_arrow_right_rounded,
                        size: 14,
                        color: isDragOver ? c.accent : c.muted,
                      ),
                      if (hasCustomIcon)
                        UiBlockIcon(
                          folder.iconName!,
                          size: 13.5,
                          color: isDragOver ? c.accent : c.muted,
                        )
                      else
                        TextCodexIcon.folder(
                          size: 13.5,
                          color: isDragOver ? c.accent : c.muted,
                        ),
                      const SizedBox(width: 1),
                      Expanded(
                        child: Text(
                          folder.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(
                            11.5,
                            weight: FontWeight.w600,
                            color: isDragOver ? c.accent : c.ink,
                          ),
                        ),
                      ),
                      if (_headerHover) ...[
                        if (widget.onCreateStoryInFolder != null)
                          _FolderMiniAction(
                            key: Key('text-studio-folder-add-${folder.id}'),
                            icon: Icons.add_rounded,
                            tooltip: '在此文件夹新建故事',
                            onTap: widget.onCreateStoryInFolder!,
                          ),
                        if (widget.onEditFolder != null)
                          _FolderMiniAction(
                            key: Key('text-studio-folder-edit-${folder.id}'),
                            icon: Icons.edit_outlined,
                            tooltip: '编辑文件夹名称与图标',
                            onTap: widget.onEditFolder!,
                          ),
                        if (widget.onDeleteFolder != null)
                          _FolderMiniAction(
                            key: Key('text-studio-folder-delete-${folder.id}'),
                            icon: Icons.delete_outline,
                            tooltip: '删除文件夹（故事将回到根目录）',
                            onTap: widget.onDeleteFolder!,
                          ),
                      ] else
                        Text(
                          '${widget.stories.length}',
                          style: UiText.mono(
                            10,
                            color: isDragOver ? c.accent : c.faint,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (widget.expanded)
              Padding(
                padding: const EdgeInsets.only(left: 11, top: 2, bottom: 2),
                child: Container(
                  padding: const EdgeInsets.only(left: 7),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: isDragOver
                            ? c.accent
                            : c.border.withValues(alpha: .85),
                        width: 1,
                      ),
                    ),
                  ),
                  child: widget.stories.isEmpty && !widget.isFiltering
                      ? Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          child: Text(
                            '拖入故事或点 + 新建',
                            style: UiText.sans(10.5, color: c.faint),
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 3,
                          children: [
                            for (final story in widget.stories)
                              widget.buildStory(story),
                          ],
                        ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _FolderMiniAction extends StatefulWidget {
  const _FolderMiniAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_FolderMiniAction> createState() => _FolderMiniActionState();
}

class _FolderMiniActionState extends State<_FolderMiniAction> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            width: 19,
            height: 19,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? c.control : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Icon(
              widget.icon,
              size: 12.5,
              color: _hover ? c.ink : c.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _StoryListItem extends StatefulWidget {
  const _StoryListItem({
    required this.story,
    this.modelOption,
    required this.active,
    required this.isAdventure,
    this.rp = false,
    this.minimalNaiStoryCard = false,
    this.folders = const [],
    required this.onTap,
    required this.onDelete,
    this.onMoveToFolder,
  });

  final TextStory story;
  final TextModelOption? modelOption;
  final bool active;
  final bool isAdventure;
  final bool minimalNaiStoryCard, rp;
  final List<TextStoryFolder> folders;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final ValueChanged<String?>? onMoveToFolder;

  @override
  State<_StoryListItem> createState() => _StoryListItemState();
}

class _StoryListItemState extends State<_StoryListItem> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final s = widget.story;
    if (widget.rp) {
      final intro =
          s.blocks
              .where((b) => !b.source.isOoc && !b.source.isUserMessage)
              .lastOrNull
              ?.activeText
              .trim() ??
          '';
      final active = widget.active;
      return MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: UiPressable(
          key: Key('text-studio-story-card-${s.id}'),
          onTap: widget.onTap,
          builder: (_, hover) => Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
            decoration: BoxDecoration(
              color: active
                  ? c.amber.withValues(alpha: .11)
                  : hover
                  ? c.hover
                  : null,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              spacing: 10,
              children: [
                UiGlyph(
                  s.isForked ? UiGlyphs.branch : UiGlyphs.chat,
                  size: 15,
                  color: active ? c.goldInk : c.muted,
                ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          13,
                          color: active ? c.goldInk : c.ink,
                          weight: active ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                      if (intro.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          intro,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(12, color: c.muted),
                        ),
                      ],
                    ],
                  ),
                ),
                Stack(
                  alignment: Alignment.center,
                  children: [
                    if (!_hover && active)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.goldInk,
                          shape: BoxShape.circle,
                        ),
                        child: const SizedBox.square(dimension: 5),
                      ),
                    UiAnchoredMenu(
                      items: [
                        if (widget.onMoveToFolder != null) ...[
                          for (final f in widget.folders)
                            UiMenuItem(
                              glyph: UiGlyphs.folder,
                              label: f.name,
                              checked: f.id == s.folderId,
                              onTap: () => widget.onMoveToFolder!(f.id),
                            ),
                          if (s.folderId != null)
                            UiMenuItem(
                              glyph: UiGlyphs.undo,
                              label: l.rpMoveOut,
                              onTap: () => widget.onMoveToFolder!(null),
                            ),
                        ],
                        UiMenuItem(
                          glyph: UiGlyphs.trash,
                          label: l.textStudio_deleteStory,
                          danger: true,
                          divider: widget.folders.isNotEmpty,
                          onTap: widget.onDelete,
                        ),
                      ],
                      trigger: (open) => Opacity(
                        opacity: _hover ? 1 : 0,
                        child: UiIconBox(
                          key: Key('text-studio-story-move-${s.id}'),
                          glyph: UiGlyphs.more,
                          tooltip: l.ag_more,
                          size: 23,
                          onTap: open,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    final accentBar = c.ink.withValues(alpha: .72);
    final metaLeft = widget.minimalNaiStoryCard
        ? (s.genre.isNotEmpty
              ? '${s.genre.split(RegExp(r'[,，]')).first.trim()} · ${s.blocks.length} 段'
              : '${s.blocks.length} 段 · ${s.blocks.fold<int>(0, (sum, b) => sum + b.activeText.trim().length)} 字')
        : (widget.isAdventure
              ? l.textStudio_turnsShort(s.turnCount)
              : (s.genre.isNotEmpty
                    ? s.genre.split(RegExp(r'[,，]')).first.trim()
                    : l.textStudio_badgeStory));

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: Key('text-studio-story-card-${s.id}'),
        onTap: widget.onTap,
        child: Stack(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(11, 8, 10, 8),
              decoration: BoxDecoration(
                color: widget.active
                    ? c.raised
                    : (_hover
                          ? c.hover.withValues(alpha: .5)
                          : Colors.transparent),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: widget.active ? c.border : Colors.transparent,
                ),
                boxShadow: widget.active
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: c.dark ? .32 : .06,
                          ),
                          blurRadius: 3,
                          offset: const Offset(0, 1),
                        ),
                      ]
                    : null,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            if (s.isForked) ...[
                              Tooltip(
                                message: s.forkedFromStoryTitle != null
                                    ? '派生自「${s.forkedFromStoryTitle}」'
                                    : '平行分支',
                                child: Icon(
                                  Icons.call_split_rounded,
                                  size: 12,
                                  color: c.accent,
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: Text(
                                s.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.sans(
                                  12.5,
                                  weight: FontWeight.w600,
                                  color: c.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (_hover)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 2,
                          children: [
                            if (widget.folders.isNotEmpty &&
                                widget.onMoveToFolder != null)
                              PopupMenuButton<String>(
                                key: Key('text-studio-story-move-${s.id}'),
                                tooltip: '移至文件夹',
                                color: c.raised,
                                padding: EdgeInsets.zero,
                                onSelected: (val) => widget.onMoveToFolder!(
                                  val == '__root__' ? null : val,
                                ),
                                itemBuilder: (_) => [
                                  for (final f in widget.folders)
                                    PopupMenuItem<String>(
                                      value: f.id,
                                      child: Row(
                                        spacing: 6,
                                        children: [
                                          if (f.iconName != null &&
                                              f.iconName!.isNotEmpty)
                                            UiBlockIcon(
                                              f.iconName!,
                                              size: 13,
                                              color: s.folderId == f.id
                                                  ? c.accent
                                                  : c.muted,
                                            )
                                          else
                                            TextCodexIcon.folder(
                                              size: 13.5,
                                              color: s.folderId == f.id
                                                  ? c.accent
                                                  : c.muted,
                                            ),
                                          Expanded(
                                            child: Text(
                                              f.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: UiText.sans(
                                                12,
                                                weight: s.folderId == f.id
                                                    ? FontWeight.w600
                                                    : FontWeight.w400,
                                                color: c.ink,
                                              ),
                                            ),
                                          ),
                                          if (s.folderId == f.id)
                                            Icon(
                                              Icons.check_rounded,
                                              size: 13,
                                              color: c.accent,
                                            ),
                                        ],
                                      ),
                                    ),
                                  if (s.folderId != null) ...[
                                    const PopupMenuDivider(),
                                    PopupMenuItem<String>(
                                      value: '__root__',
                                      child: Row(
                                        spacing: 6,
                                        children: [
                                          Icon(
                                            Icons.drive_file_move_rtl_outlined,
                                            size: 13.5,
                                            color: c.muted,
                                          ),
                                          Text(
                                            '移出文件夹（根目录）',
                                            style: UiText.sans(
                                              12,
                                              color: c.muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: Icon(
                                    Icons.drive_file_move_outlined,
                                    size: 13.5,
                                    color: c.muted,
                                  ),
                                ),
                              ),
                            Tooltip(
                              message: l.textStudio_deleteStory,
                              child: InkWell(
                                onTap: widget.onDelete,
                                borderRadius: BorderRadius.circular(4),
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: Icon(
                                    Icons.delete_outline,
                                    size: 13.5,
                                    color: c.muted,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      else if (!widget.minimalNaiStoryCard)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: c.control,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: c.border),
                          ),
                          child: Text(
                            widget.isAdventure
                                ? l.textStudio_badgeAdventure
                                : l.textStudio_badgeStory,
                            style: UiText.sans(
                              10,
                              weight: FontWeight.w500,
                              color: c.muted,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          metaLeft,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.mono(10.5, color: c.faint),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (!widget.minimalNaiStoryCard) ...[
                        Tooltip(
                          message: s.isThirdPartyEngine
                              ? l.textStudio_engineThirdParty
                              : l.textStudio_engineOfficial,
                          child: TextStoryEngineBadge(
                            key: Key('story-engine-badge-${s.id}'),
                            engine: s.engine,
                            modelOption: widget.modelOption,
                            modelId: s.modelId,
                            size: 13,
                          ),
                        ),
                        const SizedBox(width: 5),
                      ],
                      Text(
                        _formatRelativeTime(s.updatedAt),
                        style: UiText.mono(10.5, color: c.faint),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (widget.active)
              Positioned(
                left: 0,
                top: 8,
                bottom: 8,
                width: 2.5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: accentBar,
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(3),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
