import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/scene_html_sanitizer.dart';
import '../../../data/models/text_studio/text_narrative_stage_parser.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../prompt_assistant/models/prompt_task_definitions.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../kit/app_visibility_scope.dart';
import '../kit/ui_block_pill.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_text.dart';
import 'scene_forge_icon.dart';
import 'text_codex_icons.dart';
import 'text_pixel_icon.dart';
import 'text_studio_character_workbench.dart';
import 'text_studio_composer_fx.dart';
import 'text_studio_context_ui.dart';
import 'text_studio_contract.dart';
import 'text_studio_deck_ui.dart';
import 'text_studio_dice_ui.dart';
import 'text_studio_engine_badge.dart';
import 'text_studio_markdown.dart';
import 'text_studio_proactive_ui.dart';
import '../writing_studio/writing_studio_icons.dart';
import 'text_studio_soundscape_panel.dart';
import 'text_studio_stage_ui.dart';
import 'text_studio_visual_panel.dart';
import 'text_studio_v2_dialogs.dart';

export 'text_studio_context_ui.dart' show formatTextStudioTokens;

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

  Widget _buildStoryItem(
    TextStory story,
    List<TextStoryFolder> folders,
  ) {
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
                      tooltip: isNaiStoryShelf
                          ? '导入 .story / .txt'
                          : l.textStudio_importStory,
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
                        onTap: () => setState(() => _filter = _StoryFilter.all),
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
                              onToggleCollapsed: () => widget
                                  .actions
                                  .onUpdateFolder
                                  ?.call(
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
                                  ? () =>
                                        widget.onOpenNewStoryInFolder!(folder.id)
                                  : null,
                              onEditFolder: widget.actions.onUpdateFolder != null
                                  ? () => _openEditFolderDialog(folder)
                                  : null,
                              onDeleteFolder:
                                  widget.actions.onDeleteFolder != null
                                  ? () =>
                                        widget.actions.onDeleteFolder!(folder.id)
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

          // 底部归档状态 + 导出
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
  final bool minimalNaiStoryCard;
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

/// 正文段落节点：支持来源着色、冒险 Do/Say 引用行、世界书关键词高亮、原地编辑、分支切换与场景插图。
class TextStudioStoryBlockCard extends StatefulWidget {
  const TextStudioStoryBlockCard({
    super.key,
    required this.block,
    required this.isAdventure,
    this.isThirdPartyEngine = true,
    required this.isLast,
    required this.isStreamingThis,
    required this.prefs,
    required this.activeLorebooks,
    this.storyId,
    this.regexRules = const [],
    this.liveThinkingText = '',
    this.liveThinkingCompleted = false,
    this.liveToolSteps = const [],
    this.activePersona,
    required this.onCycleBranch,
    required this.onEditBlock,
    this.onEditAndResendBlock,
    this.onRetryThis,
    required this.onRewindHere,
    this.onForkHere,
    required this.onAttachImage,
    required this.onToggleIllusCollapsed,
    required this.onRemoveIllus,
    required this.onSendToImage,
    required this.onTapLoreKeyword,
    this.onStageAudioCue,
    this.hasVisualAssets = false,
    this.onStageVisualCue,
    this.onInspectVisualOp,
    this.onBeginReplay,
  });

  final TextStoryBlock block;
  final bool isAdventure;
  final bool isThirdPartyEngine;
  final bool isLast;
  final bool isStreamingThis;
  final TextReadingPrefs prefs;
  final List<TextLorebookEntry> activeLorebooks;
  final String? storyId;
  final List<TextRegexRule> regexRules;
  final String liveThinkingText;
  final bool liveThinkingCompleted;
  final List<TextStoryToolStep> liveToolSteps;
  final TextPersona? activePersona;
  final ValueChanged<int> onCycleBranch;
  final ValueChanged<String> onEditBlock;
  final ValueChanged<String>? onEditAndResendBlock;
  final VoidCallback? onRetryThis;
  final VoidCallback onRewindHere;
  final VoidCallback? onForkHere;
  final VoidCallback onAttachImage;
  final VoidCallback onToggleIllusCollapsed;
  final VoidCallback onRemoveIllus;
  final VoidCallback onSendToImage;
  final ValueChanged<TextLorebookEntry> onTapLoreKeyword;
  final void Function(TextStageAudioOp op, {required bool isReplay})?
  onStageAudioCue;
  final bool hasVisualAssets;
  final void Function(TextStageVisualOp op, {required bool isReplay})?
  onStageVisualCue;
  final ValueChanged<int>? onInspectVisualOp;
  final VoidCallback? onBeginReplay;

  @override
  State<TextStudioStoryBlockCard> createState() =>
      _TextStudioStoryBlockCardState();
}

class _TextStudioStoryBlockCardState extends State<TextStudioStoryBlockCard> {
  var _hover = false;
  var _editing = false;
  var _replayToken = 0;
  var _skipReplayToken = 0;
  var _replaying = false;
  late TextEditingController _editController;

  @override
  void initState() {
    super.initState();
    _editController = TextEditingController(text: widget.block.activeText);
  }

  @override
  void didUpdateWidget(covariant TextStudioStoryBlockCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_editing && oldWidget.block.activeText != widget.block.activeText) {
      _editController.text = widget.block.activeText;
    }
    if (oldWidget.block.id != widget.block.id ||
        oldWidget.block.branchIndex != widget.block.branchIndex) {
      _replaying = false;
    }
  }

  void _toggleReplay() {
    if (widget.isStreamingThis) return;
    if (_replaying) {
      setState(() {
        _skipReplayToken++;
        _replaying = false;
      });
    } else {
      widget.onBeginReplay?.call();
      setState(() {
        _replayToken++;
        _replaying = true;
      });
    }
  }

  @override
  void dispose() {
    _editController.dispose();
    super.dispose();
  }

  void _startEdit() {
    if (widget.isStreamingThis) return;
    _editController.text = widget.block.activeText;
    setState(() => _editing = true);
  }

  void _saveEdit() {
    final text = _editController.text.trim();
    if (text.isNotEmpty) {
      widget.onEditBlock(text);
    }
    setState(() => _editing = false);
  }

  void _editAndResend() {
    final text = _editController.text.trim();
    if (text.isNotEmpty) {
      final resend = widget.onEditAndResendBlock;
      if (resend != null && widget.block.source.isUserMessage) {
        resend(text);
      } else {
        widget.onEditBlock(text);
      }
    }
    setState(() => _editing = false);
  }

  TextStyle _proseStyle(UiColors c, {FontWeight? weight, bool forceSans = false}) {
    final base = UiText.sans(
      forceSans ? (widget.prefs.fontSize - 1.0).clamp(12.5, 16.0) : widget.prefs.fontSize,
      weight: weight ?? FontWeight.w400,
      color: c.ink,
      height: forceSans ? 1.68 : 1.88,
    );
    if (forceSans || !widget.prefs.serifFont) return base;
    return base.copyWith(
      fontFamily: 'Georgia',
      fontFamilyFallback: const [
        'Source Han Serif SC',
        'Noto Serif SC',
        'SimSun',
        'HarmonyOS Sans SC',
      ],
    );
  }

  Widget _buildRichProse(
    UiColors c,
    String rawText, {
    bool isOoc = false,
    bool shrinkWrapWidth = false,
  }) {
    final text = rawText.replaceFirst(RegExp(r'^[\r\n]+'), '');
    final style = _proseStyle(
      c,
      forceSans: isOoc,
      weight:
          widget.block.source == TextBlockSource.doAction ||
              widget.block.source == TextBlockSource.sayAction
          ? FontWeight.w500
          : FontWeight.w400,
    );
    final caret = widget.isStreamingThis
        ? _StreamingCaret(
            key: const Key('text-studio-streaming-caret'),
            color: isOoc ? c.evo : c.accent,
            fontSize: style.fontSize ?? 15,
            blinking: text.isEmpty,
            leadingGap: text.isNotEmpty ? 2.0 : 0.0,
          )
        : null;

    if (isOoc) {
      return TextStudioMarkdown(
        data: text,
        fontSize: style.fontSize ?? 14.0,
        lineHeight: style.height ?? 1.68,
        textColor: c.ink,
        selectable: !widget.isStreamingThis,
        shrinkWrapWidth: shrinkWrapWidth,
        trailingCaret: caret,
      );
    }

    final isPlayerAction =
        widget.block.source == TextBlockSource.doAction ||
        widget.block.source == TextBlockSource.sayAction;
    if (widget.isThirdPartyEngine && !isPlayerAction) {
      return TextStudioStageProseView(
        rawText: text,
        baseStyle: style,
        isStreaming: widget.isStreamingThis,
        revealSpeed: widget.prefs.textRevealSpeed,
        enableStageFx: widget.prefs.enableStageFx,
        replayToken: _replayToken,
        skipReplayToken: _skipReplayToken,
        onReplayActiveChanged: (active) {
          if (mounted && _replaying != active) {
            setState(() => _replaying = active);
          }
        },
        onStageAudioCue: widget.onStageAudioCue,
        hasVisualAssets: widget.hasVisualAssets,
        onStageVisualCue: widget.onStageVisualCue,
        onInspectVisualOp: widget.onInspectVisualOp,
        activeLorebooks: widget.activeLorebooks,
        onTapLoreKeyword: widget.onTapLoreKeyword,
        trailingCaret: caret,
      );
    }

    // #4 画布净化：玩家行动/对话不再高亮世界书绿框，保持干净书页阅读感。
    if (caret == null) {
      if (shrinkWrapWidth) {
        return SelectionArea(child: Text(text, style: style));
      }
      return SelectableText(text, style: style);
    }
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          if (text.isNotEmpty) TextSpan(text: text),
          WidgetSpan(alignment: PlaceholderAlignment.middle, child: caret),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final blk = widget.block;
    final isDo = blk.source == TextBlockSource.doAction;
    final isSay = blk.source == TextBlockSource.sayAction;
    final isOocUser = blk.source == TextBlockSource.oocUser;
    final isOocAi = blk.source == TextBlockSource.oocAi;
    final isOoc = blk.source.isOoc;

    // #5 语义竖线收窄：
    // - 玩家侧（行动/对话/幕后）保留右侧竖线；
    // - 剧情侧仅特殊块（幕后 AI 紫线 + 主动事件主题色线）保留左侧竖线，
    //   常规正文/开场白/修订/小说续写去左线并与大标题左缘严丝合缝对齐。
    final isRightUserBlock = isDo || isSay || isOocUser;
    final hasProactiveMeta =
        widget.isThirdPartyEngine && blk.proactive != null;
    final hasLeftSpecialBar = isOocAi || hasProactiveMeta;
    Color barColor = Colors.transparent;
    if (isOocUser) {
      barColor = c.evo.withValues(alpha: _hover ? .92 : .72);
    } else if (isOocAi) {
      barColor = c.evo.withValues(alpha: _hover ? .68 : .44);
    } else if (isDo) {
      barColor = c.ink.withValues(alpha: _hover ? .32 : (c.dark ? .18 : .16));
    } else if (isSay) {
      barColor = c.warn.withValues(alpha: _hover ? .62 : .42);
    } else if (hasProactiveMeta) {
      final pTone = resolveProactiveToneColor(
        c,
        blk.proactive!.effectiveTone,
      );
      barColor = pTone.withValues(alpha: _hover ? .72 : .48);
    }

    if (_editing) {
      final canResendUser =
          blk.source.isUserMessage && widget.onEditAndResendBlock != null;
      final showSaveOnly = canResendUser && !widget.isLast;
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: c.raised,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: c.accent, width: 1.2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () =>
                    setState(() => _editing = false),
                const SingleActivator(
                  LogicalKeyboardKey.enter,
                  control: true,
                ): canResendUser ? _editAndResend : _saveEdit,
              },
              child: TextField(
                key: Key('text-studio-edit-field-${blk.id}'),
                controller: _editController,
                autofocus: true,
                maxLines: null,
                minLines: 2,
                style: _proseStyle(c),
                decoration: uiBareDecoration(),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.only(top: 8),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.border)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 6,
                children: [
                  _GhostMiniButton(
                    label: '${l.common_cancel} Esc',
                    onTap: () => setState(() => _editing = false),
                  ),
                  if (showSaveOnly)
                    Tooltip(
                      message: '仅修改本地文本，保留下方后续段落',
                      child: _GhostMiniButton(
                        key: const Key('text-studio-edit-save-only-btn'),
                        label: '仅保存',
                        onTap: _saveEdit,
                      ),
                    ),
                  _BrandMiniButton(
                    key: Key(
                      canResendUser
                          ? 'text-studio-edit-send-btn'
                          : 'text-studio-edit-save-btn',
                    ),
                    icon: canResendUser ? Icons.send_rounded : null,
                    label: canResendUser
                        ? l.textStudio_actionOocSend
                        : l.textStudio_saveEdit,
                    shortcutHint: 'Ctrl↵',
                    height: 28,
                    onTap: canResendUser ? _editAndResend : _saveEdit,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final displayProse = isOoc
        ? blk.activeText
        : TextRegexApplier.apply(
            blk.activeText,
            widget.regexRules,
            stage: TextRegexStage.displayOnly,
            storyId: widget.storyId,
          );
    final trimmedProse = displayProse.replaceFirst(RegExp(r'^[\r\n]+'), '');
    final showActions = (_hover || _replaying) && !widget.isStreamingThis;
    final showPlayerSayHeader =
        widget.isThirdPartyEngine &&
        isSay &&
        widget.activePersona != null &&
        widget.activePersona!.name.trim().isNotEmpty;
    final inlineRightActions =
        (isDo || (isSay && !showPlayerSayHeader)) &&
        !trimmedProse.contains('\n') &&
        trimmedProse.length <= 20 &&
        blk.illustration == null;

    final isAiReply =
        blk.source == TextBlockSource.ai || blk.source == TextBlockSource.oocAi;
    final canReplay =
        widget.isThirdPartyEngine &&
        !isOoc &&
        (blk.source == TextBlockSource.ai ||
            blk.source == TextBlockSource.prompt) &&
        widget.prefs.enableStageFx &&
        TextNarrativeStageParser.hasReplayableStagePerformance(blk.activeText);

    Widget buildActionRow() => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        if (canReplay)
          _TinyAction(
            key: const Key('text-studio-block-replay-btn'),
            icon: _replaying
                ? Icons.skip_next_rounded
                : Icons.replay_rounded,
            label: _replaying ? '跳过重演' : '重演',
            accent: _replaying,
            onTap: _toggleReplay,
          ),
        _TinyAction(label: l.textStudio_edit, onTap: _startEdit),
        if (widget.isLast && isAiReply && widget.onRetryThis != null)
          _TinyAction(
            key: const Key('text-studio-block-retry-btn'),
            icon: Icons.refresh_rounded,
            label: l.textStudio_retry,
            onTap: widget.onRetryThis!,
          ),
        if (!widget.isLast)
          _TinyAction(
            label: l.textStudio_rewindHere,
            onTap: widget.onRewindHere,
          ),
        if (!isOoc && widget.onForkHere != null)
          _TinyAction(
            label: '分叉',
            onTap: widget.onForkHere!,
          ),
        if (!isOoc) ...[
          _TinyAction(
            label: l.textStudio_attachLocalImage,
            onTap: widget.onAttachImage,
          ),
          _TinyAction(
            label: l.textStudio_sendToImage,
            accent: true,
            onTap: widget.onSendToImage,
          ),
        ],
      ],
    );

    Widget buildBranchPager() => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _TinyAction(label: '‹', onTap: () => widget.onCycleBranch(-1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Text(
            '${blk.branchIndex + 1}/${blk.branches.length}',
            style: UiText.mono(10.5, color: c.muted),
          ),
        ),
        _TinyAction(label: '›', onTap: () => widget.onCycleBranch(1)),
      ],
    );

    final effectiveThinking = widget.isThirdPartyEngine
        ? (widget.isStreamingThis ? widget.liveThinkingText : blk.activeThinking)
        : '';
    final effectiveToolSteps = widget.isThirdPartyEngine
        ? (widget.isStreamingThis ? widget.liveToolSteps : blk.activeToolSteps)
        : const <TextStoryToolStep>[];
    final showHarnessThinking =
        widget.isThirdPartyEngine &&
        isAiReply &&
        effectiveThinking.trim().isNotEmpty;
    final showHarnessTools =
        widget.isThirdPartyEngine && isAiReply && effectiveToolSteps.isNotEmpty;

    // B9-1：按行框半行距与 HarmonyOS Sans SC 字形上下偏移精确校准（顶部 0px、底端扣 1.8px 抵消基线偏下），
    // TextStudioProseMarkdown 用 Column(spacing: 8)、TextStudioMarkdown 用 pPadding: zero + blockSpacing: 8，
    // 末段下方均无多余 8px 留白，确保竖线上下端严丝合缝贴齐首行字顶与末行字底。
    final proseFs = widget.prefs.fontSize;
    final proseVisualInset = (proseFs * (1.88 - 0.90) / 2.0).clamp(3.0, 12.0);
    final oocFs = (proseFs - 1.0).clamp(12.5, 16.0);
    final oocVisualInset = (oocFs * (1.68 - 0.90) / 2.0).clamp(2.5, 9.0);
    final hasVisibleRolls =
        widget.isThirdPartyEngine && blk.rollChecks.any((r) => !r.hidden);
    final hasBlockActions =
        widget.isThirdPartyEngine &&
        (blk.invokedActions.isNotEmpty || blk.discardedActions.isNotEmpty);
    final barTopInset =
        (isOoc ||
            hasProactiveMeta ||
            hasVisibleRolls ||
            hasBlockActions ||
            showPlayerSayHeader)
        ? 2.0
        : proseVisualInset;
    final barBottomInset = isOoc
        ? (oocVisualInset - 1.6).clamp(1.0, 8.0)
        : (proseVisualInset - 1.8).clamp(1.5, 11.0);

    final barLeftPad = isRightUserBlock
        ? 6.0
        : (hasLeftSpecialBar ? 14.0 : 0.0);
    final barRightPad = isRightUserBlock ? 14.0 : 6.0;

    Widget buildOocBadge() => Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: c.evo.withValues(alpha: isOocUser ? .18 : .12),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: c.evo.withValues(alpha: .32)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Icon(
            isOocUser ? Icons.forum_outlined : Icons.tune_rounded,
            size: 11.5,
            color: c.evo,
          ),
          Text(
            isOocUser ? l.textStudio_oocUserBadge : l.textStudio_oocAiBadge,
            style: UiText.sans(10.5, weight: FontWeight.w600, color: c.evo),
          ),
        ],
      ),
    );

    Widget? buildPlayerPrefix() {
      if (isDo) {
        return Padding(
          padding: EdgeInsets.only(
            right: 8,
            top: (proseVisualInset - 2.6).clamp(1.5, 7.0),
          ),
          child: Text(
            '>',
            style: UiText.mono(13, weight: FontWeight.w700, color: c.muted),
          ),
        );
      }
      if (isSay && !showPlayerSayHeader) {
        return Padding(
          padding: EdgeInsets.only(
            right: 6,
            top: (proseVisualInset - 4.6).clamp(0.5, 5.0),
          ),
          child: Text(
            '“',
            style: UiText.sans(16, weight: FontWeight.w700, color: c.warn),
          ),
        );
      }
      return null;
    }

    final proseCard = MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onDoubleTap: _startEdit,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final availWidth = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 720.0;
            final useInlineActions =
                inlineRightActions && (!isRightUserBlock || availWidth >= 520);
            final innerAvailW = math.max(
              0.0,
              availWidth - barLeftPad - barRightPad,
            );
            final rightMaxContentW = math.min(
              innerAvailW,
              math.max(220.0, innerAvailW * 0.84),
            );
            final prefixWidget = buildPlayerPrefix();

            return Padding(
              key: isOoc ? Key('text-studio-ooc-block-${blk.id}') : null,
              padding: EdgeInsets.only(
                top: isRightUserBlock ? 2 : 0,
                bottom: useInlineActions ? 8 : (isOocAi ? 2 : 0),
              ),
              child: SizedBox(
                key: Key('text-studio-block-surface-${blk.id}'),
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      children: [
                        Padding(
                          padding: EdgeInsets.only(
                            left: barLeftPad,
                            right: barRightPad,
                          ),
                          child: isRightUserBlock
                              ? (useInlineActions
                                    ? Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.end,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Padding(
                                            padding: EdgeInsets.only(
                                              right: 12,
                                              top: (proseVisualInset - 3.0)
                                                  .clamp(1.0, 6.0),
                                            ),
                                            child: IgnorePointer(
                                              ignoring: !showActions,
                                              child: AnimatedOpacity(
                                                opacity: showActions ? 1 : 0,
                                                duration: const Duration(
                                                  milliseconds: 130,
                                                ),
                                                child: buildActionRow(),
                                              ),
                                            ),
                                          ),
                                          Flexible(
                                            child: Column(
                                              key: Key(
                                                'text-studio-user-bubble-${blk.id}',
                                              ),
                                              mainAxisSize: MainAxisSize.min,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              children: [
                                                if (hasBlockActions)
                                                  TextBlockActionChips(
                                                    invokedActions:
                                                        blk.invokedActions,
                                                    discardedActions:
                                                        blk.discardedActions,
                                                    alignEnd: true,
                                                  ),
                                                if (displayProse
                                                        .trim()
                                                        .isNotEmpty ||
                                                    !hasBlockActions)
                                                  Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      if (prefixWidget != null)
                                                        prefixWidget,
                                                      Flexible(
                                                        child: _buildRichProse(
                                                          c,
                                                          displayProse,
                                                          isOoc: isOoc,
                                                          shrinkWrapWidth: true,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      )
                                    : Align(
                                        alignment: Alignment.centerRight,
                                        child: ConstrainedBox(
                                          constraints: BoxConstraints(
                                            maxWidth: rightMaxContentW,
                                          ),
                                          child: Column(
                                            key: Key(
                                              'text-studio-user-bubble-${blk.id}',
                                            ),
                                            crossAxisAlignment:
                                                CrossAxisAlignment.end,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (isOocUser) ...[
                                                buildOocBadge(),
                                                const SizedBox(height: 5),
                                              ],
                                              if (showPlayerSayHeader)
                                                TextPlayerSayHeader(
                                                  name: widget.activePersona!
                                                      .name
                                                      .trim(),
                                                  subtitle:
                                                      _compactPersonaSubtitle(
                                                        widget.activePersona!
                                                            .description,
                                                      ),
                                                  lineWidth:
                                                      _estimatePlayerSayLineWidth(
                                                        displayProse,
                                                        widget.prefs.fontSize,
                                                        rightMaxContentW,
                                                      ),
                                                ),
                                              if (hasBlockActions)
                                                TextBlockActionChips(
                                                  invokedActions:
                                                      blk.invokedActions,
                                                  discardedActions:
                                                      blk.discardedActions,
                                                  alignEnd: true,
                                                ),
                                              if (displayProse
                                                      .trim()
                                                      .isNotEmpty ||
                                                  !hasBlockActions)
                                                Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    if (prefixWidget != null)
                                                      prefixWidget,
                                                    Flexible(
                                                      child: _buildRichProse(
                                                        c,
                                                        displayProse,
                                                        isOoc: isOoc,
                                                        shrinkWrapWidth: true,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                            ],
                                          ),
                                        ),
                                      ))
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (isOoc) ...[
                                      Row(
                                        spacing: 6,
                                        children: [buildOocBadge()],
                                      ),
                                      const SizedBox(height: 5),
                                    ] else if (hasProactiveMeta)
                                      TextProactiveBlockEyebrow(
                                        key: Key(
                                          'text-studio-proactive-eyebrow-${blk.id}',
                                        ),
                                        meta: blk.proactive!,
                                      ),
                                    if (hasVisibleRolls)
                                      TextRollResultStrip(
                                        results: blk.rollChecks,
                                      ),
                                    if (hasBlockActions)
                                      TextBlockActionChips(
                                        invokedActions: blk.invokedActions,
                                        discardedActions: blk.discardedActions,
                                        alignEnd: false,
                                      ),
                                    if (displayProse.trim().isNotEmpty ||
                                        (!hasBlockActions && !hasVisibleRolls))
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          if (prefixWidget != null)
                                            prefixWidget,
                                          Expanded(
                                            child: _buildRichProse(
                                              c,
                                              displayProse,
                                              isOoc: isOoc,
                                            ),
                                          ),
                                          if (useInlineActions) ...[
                                            const SizedBox(width: 8),
                                            Padding(
                                              padding: EdgeInsets.only(
                                                top: (proseVisualInset - 3.0)
                                                    .clamp(1.0, 6.0),
                                              ),
                                              child: IgnorePointer(
                                                ignoring: !showActions,
                                                child: AnimatedOpacity(
                                                  opacity: showActions ? 1 : 0,
                                                  duration: const Duration(
                                                    milliseconds: 130,
                                                  ),
                                                  child: buildActionRow(),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                  ],
                                ),
                        ),
                        if (barColor != Colors.transparent)
                          Positioned(
                            left: isRightUserBlock ? null : 0,
                            right: isRightUserBlock ? 0 : null,
                            top: barTopInset,
                            bottom: barBottomInset,
                            width: 2,
                            child: DecoratedBox(
                              key: Key('text-studio-block-bar-${blk.id}'),
                              decoration: BoxDecoration(
                                color: barColor,
                                borderRadius: BorderRadius.circular(1),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (blk.illustration case final illus?
                        when widget.prefs.showIllustrations)
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          barLeftPad,
                          8,
                          barRightPad,
                          0,
                        ),
                        child: _SceneIllustrationCard(
                          illustration: illus,
                          onToggleCollapsed: widget.onToggleIllusCollapsed,
                          onRemove: widget.onRemoveIllus,
                          onSendToImage: widget.onSendToImage,
                        ),
                      ),
                    // 独立轻底栏（位于语义竖线外）：固定 19px 占位零抖动、常态隐身、悬停淡入；贴近所属段落底部而非下段顶部
                    if (!useInlineActions)
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          barLeftPad,
                          0,
                          barRightPad,
                          3,
                        ),
                        child: SizedBox(
                          height: 19,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              if (blk.hasMultipleBranches)
                                AnimatedOpacity(
                                  opacity: showActions ? 1.0 : 0.62,
                                  duration: const Duration(milliseconds: 130),
                                  child: buildBranchPager(),
                                ),
                              const Spacer(),
                              IgnorePointer(
                                ignoring: !showActions,
                                child: AnimatedOpacity(
                                  opacity: showActions ? 1 : 0,
                                  duration: const Duration(milliseconds: 130),
                                  child: buildActionRow(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );

    if (!showHarnessThinking && !showHarnessTools) {
      return proseCard;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showHarnessThinking)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: TextStudioThinkingStrip(
              key: Key('text-studio-inline-thinking-${blk.id}'),
              thinkingText: effectiveThinking,
              completed: widget.isStreamingThis
                  ? widget.liveThinkingCompleted
                  : true,
              summaryBadge: showHarnessTools
                  ? '${effectiveToolSteps.length} tools'
                  : null,
            ),
          ),
        if (showHarnessTools)
          Padding(
            padding: EdgeInsets.only(
              top: showHarnessThinking ? 0 : 6,
              bottom: 4,
            ),
            child: _StoryToolStepsBar(
              key: Key('text-studio-tool-steps-${blk.id}'),
              steps: effectiveToolSteps,
            ),
          ),
        proseCard,
      ],
    );
  }

  static String _compactPersonaSubtitle(String description) {
    final trimmed = description.trim();
    if (trimmed.isEmpty) return '';
    // 仅取首行/首段简短身份标签，不把长人设说明塞进抬头
    final firstLine = trimmed.split(RegExp(r'[\r\n。！？.!?]')).first.trim();
    if (firstLine.isEmpty) return '';
    final runes = firstLine.runes.toList();
    if (runes.length <= 18) return firstLine;
    return '${String.fromCharCodes(runes.take(16))}…';
  }

  static double _estimatePlayerSayLineWidth(
    String prose,
    double fontSize,
    double maxWidth,
  ) {
    final firstLine = prose.trim().split('\n').first;
    var units = 0.0;
    for (final r in firstLine.runes) {
      units += r > 0x7F ? 1.0 : 0.56;
    }
    final est = units * fontSize + 12.0;
    return est.clamp(160.0, math.max(160.0, maxWidth));
  }
}

class _SceneIllustrationCard extends StatelessWidget {
  const _SceneIllustrationCard({
    required this.illustration,
    required this.onToggleCollapsed,
    required this.onRemove,
    required this.onSendToImage,
  });

  final TextSceneIllustration illustration;
  final VoidCallback onToggleCollapsed;
  final VoidCallback onRemove;
  final VoidCallback onSendToImage;

  void _openLightbox(BuildContext context, File file) {
    final c = context.ui;
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: c.raised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.border),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780, maxHeight: 620),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        illustration.title,
                        style: UiText.sans(
                          13.5,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: InteractiveViewer(
                  child: Image.file(file, fit: BoxFit.contain),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    if (illustration.collapsed) {
      return InkWell(
        onTap: onToggleCollapsed,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: c.control,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: c.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Icon(Icons.image_outlined, size: 13, color: c.muted),
              Text(
                '${l.textStudio_expandIllus}: ${illustration.title}',
                style: UiText.sans(11.5, color: c.muted),
              ),
            ],
          ),
        ),
      );
    }

    final file =
        illustration.imagePath != null &&
            File(illustration.imagePath!).existsSync()
        ? File(illustration.imagePath!)
        : null;

    return Tooltip(
      message: l.textStudio_sceneIllus,
      child: Container(
        height: 94,
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            MouseRegion(
              cursor: file != null
                  ? SystemMouseCursors.click
                  : MouseCursor.defer,
              child: GestureDetector(
                onTap: file == null ? null : () => _openLightbox(context, file),
                child: SizedBox(
                  width: 168,
                  height: 94,
                  child: file != null
                      ? Image.file(file, fit: BoxFit.cover)
                      : Container(
                          color: c.control,
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.image_outlined,
                            size: 24,
                            color: c.faint,
                          ),
                        ),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 9, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            illustration.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(
                              12,
                              weight: FontWeight.w600,
                              color: c.ink,
                            ),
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
                            'V5 Full',
                            style: UiText.mono(10, color: c.muted),
                          ),
                        ),
                      ],
                    ),
                    if (illustration.prompt.isNotEmpty)
                      Text(
                        illustration.prompt,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.mono(11, color: c.faint),
                      ),
                    Row(
                      spacing: 4,
                      children: [
                        if (file != null)
                          _TinyAction(
                            label: l.textStudio_viewLargeImage,
                            onTap: () => _openLightbox(context, file),
                          ),
                        _TinyAction(
                          label: l.textStudio_collapseIllus,
                          onTap: onToggleCollapsed,
                        ),
                        _TinyAction(
                          label: l.textStudio_redrawInImage,
                          accent: true,
                          onTap: onSendToImage,
                        ),
                        const Spacer(),
                        _TinyAction(
                          label: l.textStudio_removeIllus,
                          onTap: onRemove,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 底部方案 C 悬浮单层磨砂输入框（无双色分层、无内部分隔线、外缘气息宿主 + 右侧紧凑模式菜单与语义圆钮）。
class TextStudioComposerDock extends StatefulWidget {
  const TextStudioComposerDock({
    super.key,
    required this.data,
    required this.actions,
    required this.onOpenContextModal,
    this.externalFillNotifier,
    this.showScrollToBottom = false,
    this.onScrollToBottom,
    this.onUserSubmit,
  });

  final TextStudioViewData data;
  final TextStudioActions actions;
  final VoidCallback onOpenContextModal;
  final ValueNotifier<({String text, TextComposerMode mode})?>?
  externalFillNotifier;
  final bool showScrollToBottom;
  final VoidCallback? onScrollToBottom;
  final VoidCallback? onUserSubmit;

  @override
  State<TextStudioComposerDock> createState() => _TextStudioComposerDockState();
}

class _TextStudioComposerDockState extends State<TextStudioComposerDock> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  String _lastReportedText = '';

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onComposerTextChanged);
    widget.externalFillNotifier?.addListener(_onExternalFill);
  }

  void _onComposerTextChanged() {
    final current = _controller.text;
    if (current == _lastReportedText) return;
    _lastReportedText = current;
    widget.actions.onReportComposerActivity?.call(
      hasDraft: current.trim().isNotEmpty,
      typed: current.isNotEmpty,
    );
  }

  @override
  void didUpdateWidget(covariant TextStudioComposerDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.externalFillNotifier != widget.externalFillNotifier) {
      oldWidget.externalFillNotifier?.removeListener(_onExternalFill);
      widget.externalFillNotifier?.addListener(_onExternalFill);
    }
  }

  void _onExternalFill() {
    final req = widget.externalFillNotifier?.value;
    if (req == null) return;
    widget.actions.onSetComposerMode(req.mode);
    _controller.value = TextEditingValue(
      text: req.text,
      selection: TextSelection.collapsed(offset: req.text.length),
    );
    _focusNode.requestFocus();
    widget.externalFillNotifier?.value = null;
  }

  @override
  void dispose() {
    _controller.removeListener(_onComposerTextChanged);
    widget.externalFillNotifier?.removeListener(_onExternalFill);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.data.generating) {
      widget.actions.onStopGeneration();
      return;
    }
    final story = widget.data.activeStory;
    final isThirdParty = story?.isThirdPartyEngine == true;
    final modes = story == null
        ? const <TextComposerMode>[]
        : TextComposerMode.forStoryMode(
            story.mode,
            isThirdParty: isThirdParty,
          );
    final activeMode = modes.contains(widget.data.composerMode)
        ? widget.data.composerMode
        : (modes.isNotEmpty ? modes.first : widget.data.composerMode);
    final text = _controller.text;
    if (isThirdParty &&
        activeMode == TextComposerMode.ooc &&
        text.trim().isEmpty) {
      return;
    }
    _controller.clear();
    widget.onUserSubmit?.call();
    widget.actions.onSubmitGenerate(text);
  }

  String _modeLabel(BuildContext context, TextComposerMode mode) {
    final l = context.l10n;
    return switch (mode) {
      TextComposerMode.doAction => l.textStudio_composerDo,
      TextComposerMode.sayAction => l.textStudio_composerSay,
      TextComposerMode.story =>
        widget.data.activeStory?.mode == TextStoryMode.adventure
            ? l.textStudio_composerStory
            : l.textStudio_composerAppend,
      TextComposerMode.ooc => l.textStudio_composerOoc,
      TextComposerMode.instruct => l.textStudio_composerInstruct,
    };
  }

  String _placeholder(BuildContext context, TextComposerMode mode) {
    final l = context.l10n;
    final isThirdParty = widget.data.activeStory?.isThirdPartyEngine == true;
    if (isThirdParty && mode == TextComposerMode.ooc) {
      return l.textStudio_placeholderOocChat;
    }
    return switch (mode) {
      TextComposerMode.doAction => l.textStudio_placeholderDo,
      TextComposerMode.sayAction => l.textStudio_placeholderSay,
      TextComposerMode.story => l.textStudio_placeholderStory,
      TextComposerMode.ooc ||
      TextComposerMode.instruct => l.textStudio_placeholderSteer,
    };
  }

  String _actionButtonLabel(BuildContext context, TextComposerMode mode) {
    final l = context.l10n;
    final isThirdParty = widget.data.activeStory?.isThirdPartyEngine == true;
    if (widget.data.generating) return l.textStudio_actionStop;
    if (isThirdParty && mode == TextComposerMode.ooc) {
      return l.textStudio_actionOocSend;
    }
    return switch (mode) {
      TextComposerMode.doAction => l.textStudio_actionAct,
      TextComposerMode.sayAction => l.textStudio_actionSay,
      _ => l.textStudio_actionContinue,
    };
  }

  String? _actionShortcutHint(bool isAdv, TextComposerMode mode) {
    if (widget.data.generating) return null;
    final isThirdParty = widget.data.activeStory?.isThirdPartyEngine == true;
    if ((isAdv && mode != TextComposerMode.story) ||
        (isThirdParty && mode == TextComposerMode.ooc)) {
      return '↵';
    }
    return 'Ctrl↵';
  }

  Widget _buildQuickSuggestions(TextStory story, TextComposerMode activeMode) {
    final l = context.l10n;
    final scopedMode = activeMode == TextComposerMode.sayAction
        ? TextComposerMode.sayAction
        : TextComposerMode.doAction;
    final suggestions = _effectiveAdventureSuggestions(story, scopedMode);
    final enableFx = widget.data.readingPrefs.enableStageFx;
    final VoidCallback? onRefresh =
        widget.actions.onRefreshSuggestionsForMode != null
        ? () => widget.actions.onRefreshSuggestionsForMode!(scopedMode)
        : widget.actions.onRefreshSuggestions;
    return Padding(
      padding: const EdgeInsets.fromLTRB(5, 0, 4, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: 7,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 12),
            child: Tooltip(
              key: const Key('text-studio-suggestions-header'),
              message: scopedMode == TextComposerMode.sayAction
                  ? '对话建议（Tab 切换行动 / 幕后）'
                  : '${l.textStudio_quickSuggestions}（Tab 切换对话 / 幕后）',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: _ComposerModePixelIcon(mode: scopedMode, size: 19),
              ),
            ),
          ),
          Flexible(
            child: _SuggestionStrip(
              key: ValueKey((story.id, scopedMode, Object.hashAll(suggestions))),
              child: Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 7,
                  children: [
                    for (var i = 0, animatedFxUsed = 0; i < suggestions.length; i++)
                      () {
                        final sg = suggestions[i];
                        var allowAnim = false;
                        if (sg.hasSpecialFx && animatedFxUsed < 2) {
                          allowAnim = true;
                          animatedFxUsed++;
                        }
                        return TextNarrativeChoiceChip(
                          key: ValueKey('choice-${scopedMode.name}-$i-${sg.hashCode}'),
                          suggestion: sg,
                          enableStageFx: enableFx,
                          allowAnimatedFx: allowAnim,
                          onTap: () {
                            widget.actions.onSetComposerMode(sg.mode);
                            _controller.value = TextEditingValue(
                              text: sg.text,
                              selection: TextSelection.collapsed(
                                offset: sg.text.length,
                              ),
                            );
                            _focusNode.requestFocus();
                          },
                        );
                      }(),
                  ],
                ),
              ),
            ),
          ),
          if (onRefresh != null)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 12),
              child: _SuggestionRefreshBtn(
                loading: widget.data.refreshingSuggestions,
                tooltip: scopedMode == TextComposerMode.sayAction
                    ? '换一批对话建议'
                    : l.textStudio_refreshSuggestions,
                onTap: onRefresh,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDirectorMacrosStrip(UiColors c, TextStory story) {
    final macros = widget.data.directorMacros;
    final expander = TextStudioMacroExpander.forStory(
      story,
      persona: widget.data.activePersona,
    );
    return Padding(
      key: const Key('text-studio-director-macros-bar'),
      padding: const EdgeInsets.fromLTRB(5, 0, 4, 10),
      child: Row(
        spacing: 7,
        children: [
          const Tooltip(
            key: Key('text-studio-director-macros-header'),
            message: '幕后导演宏（Tab 切回行动 / 对话）',
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 2),
              child: _ComposerModePixelIcon(
                mode: TextComposerMode.ooc,
                size: 19,
              ),
            ),
          ),
          Expanded(
            child: _SuggestionStrip(
              maskKey: const Key('text-studio-director-macros-scroll'),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  for (final m in macros)
                    Tooltip(
                      message:
                          '${m.instruction}${m.autoSubmit ? '（点击直发）' : '（填入微调）'}',
                      child: InkWell(
                        onTap: () {
                          final text = expander.expand(m.instruction);
                          if (m.autoSubmit) {
                            widget.onUserSubmit?.call();
                            widget.actions.onSubmitGenerate(text);
                          } else {
                            _controller.value = TextEditingValue(
                              text: text,
                              selection: TextSelection.collapsed(
                                offset: text.length,
                              ),
                            );
                            _focusNode.requestFocus();
                          }
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          height: 28,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: c.evo.withValues(alpha: .10),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: c.evo.withValues(alpha: .32),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 4,
                            children: [
                              Text(
                                m.label,
                                style: UiText.sans(
                                  11.5,
                                  weight: FontWeight.w500,
                                  color: c.ink,
                                ),
                              ),
                              if (m.autoSubmit)
                                Icon(
                                  Icons.north_east_rounded,
                                  size: 11,
                                  color: c.evo,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final story = widget.data.activeStory;
    if (story == null) return const SizedBox.shrink();
    final isAdv = story.mode == TextStoryMode.adventure;
    final modes = TextComposerMode.forStoryMode(
      story.mode,
      isThirdParty: story.isThirdPartyEngine,
    );
    final activeMode = modes.contains(widget.data.composerMode)
        ? widget.data.composerMode
        : modes.first;
    final ctx = widget.data.contextAssembly;
    final tpStats = widget.data.thirdPartyContextStats;
    final totalTok = story.isThirdPartyEngine
        ? (widget.data.piContextTokens ?? tpStats?.estimatedTotalTokens ?? 0)
        : (ctx?.totalTokens ?? 0);
    final budgetTok = story.isThirdPartyEngine
        ? (widget.data.piContextWindow ??
              tpStats?.contextWindow ??
              widget.data.activeModel.contextLimit)
        : (ctx?.contextBudget ?? 28672);
    final isThirdPartyOoc =
        story.isThirdPartyEngine && activeMode == TextComposerMode.ooc;
    final enableFx =
        story.isThirdPartyEngine && widget.data.readingPrefs.enableStageFx;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final useBlur =
        !reducedMotion &&
        (story.isOfficialEngine || widget.data.readingPrefs.enableStageFx);
    final activeAuraFx = (!isThirdPartyOoc && enableFx)
        ? story.stageState.composerFx
        : TextComposerAuraFx.none;
    final auraTone = TextComposerAuraHost.resolveActiveTone(
      c,
      activeAuraFx,
      story.stageState.composerTone,
    );

    return Container(
      key: const Key('text-studio-composer-dock-surface'),
      padding: const EdgeInsets.fromLTRB(22, 6, 22, 18),
      color: Colors.transparent,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: widget.data.readingPrefs.columnWidth + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showScrollToBottom && widget.onScrollToBottom != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Align(
                  alignment: Alignment.center,
                  child: _ScrollToBottomPill(
                    label: l.textStudio_scrollToBottom,
                    useBlur: useBlur,
                    onTap: widget.onScrollToBottom!,
                  ),
                ),
              ),
            if (story.isThirdPartyEngine &&
                isAdv &&
                widget.data.readingPrefs.showSuggestions &&
                !widget.data.generating &&
                !isThirdPartyOoc &&
                story.pendingRollCheck == null)
              _buildQuickSuggestions(story, activeMode),
            if (isThirdPartyOoc &&
                !widget.data.generating &&
                widget.data.directorMacros.isNotEmpty)
              _buildDirectorMacrosStrip(c, story),
            // 居上：居中非满行的待投掷检定卡（留白透气）
            if (story.isThirdPartyEngine &&
                !isThirdPartyOoc &&
                story.pendingRollCheck != null)
              TextPendingRollCheckCard(
                check: story.pendingRollCheck!,
                disabled: widget.data.generating,
                onPlayRollSfx: widget.actions.onSoundscapePlaySfx == null
                    ? null
                    : (sfxId) =>
                        widget.actions.onSoundscapePlaySfx!(sfxId, vol: 0.85),
                onResolved: (res) =>
                    widget.actions.onRollCheckResolved?.call(res),
                onDismiss: () => widget.actions.onDismissRollCheck?.call(),
              ),
            // 居下贴边：30px 纤细 A2 动态事件倒计时条紧贴 Composer 上沿
            if (story.isThirdPartyEngine &&
                story.proactiveEnabled &&
                !isThirdPartyOoc &&
                story.activeDeadlineEvent != null)
              TextProactiveDeadlineStrip(
                event: story.activeDeadlineEvent!,
                onTogglePause: () => widget.actions.onToggleDeadlinePaused
                    ?.call(story.activeDeadlineEvent!.id),
                onDismiss: () => widget.actions.onDismissDeadlineEvent
                    ?.call(story.activeDeadlineEvent!.id),
              ),
            TextComposerAuraHost(
              fx: activeAuraFx,
              tone: story.stageState.composerTone,
              enabled: enableFx && !isThirdPartyOoc,
              borderRadius: 18,
              child: ListenableBuilder(
                listenable: _focusNode,
                builder: (context, child) {
                  final baseRim = TextStudioGlassStyle.rim(c);
                  Color cardBorder = _focusNode.hasFocus
                      ? c.strong
                      : baseRim;
                  if (activeMode == TextComposerMode.sayAction) {
                    cardBorder = Color.lerp(baseRim, c.warn, 0.38)!;
                  } else if (isThirdPartyOoc) {
                    cardBorder = Color.lerp(baseRim, c.evo, 0.50)!;
                  } else if (activeMode == TextComposerMode.ooc ||
                      activeMode == TextComposerMode.instruct) {
                    cardBorder = c.accent.withValues(alpha: 0.65);
                  } else if (auraTone != null) {
                    cardBorder = Color.lerp(
                      baseRim,
                      auraTone,
                      c.dark ? 0.36 : 0.44,
                    )!;
                  }

                  final innerWithTopHl = Stack(
                    children: [
                      child!,
                      Positioned(
                        top: 0,
                        left: 10,
                        right: 10,
                        height: 1,
                        child: IgnorePointer(
                          child: ColoredBox(
                            color: TextStudioGlassStyle.topHighlight(c),
                          ),
                        ),
                      ),
                    ],
                  );

                  // T3 Code 性能铁律：仅在开启特效且非减少动态时挂载 BackdropFilter，关闭时彻底卸载。
                  final body = useBlur
                      ? BackdropFilter(
                          key: const Key('text-studio-composer-backdrop'),
                          filter: buildTextStudioGlassFilter(
                            sigma: 20,
                            saturation: 1.52,
                          ),
                          child: innerWithTopHl,
                        )
                      : innerWithTopHl;

                  return AnimatedContainer(
                    key: const Key('text-studio-composer-card'),
                    duration: const Duration(milliseconds: 160),
                    decoration: BoxDecoration(
                      color: TextStudioGlassStyle.composerFill(
                        c,
                        frosted: useBlur,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: TextStudioGlassStyle.composerShadows(c),
                    ),
                    // 11.2: 边框置于 foregroundDecoration，避免圆角处被内层吃断 1px 边框
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: cardBorder),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: body,
                  );
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (story.isThirdPartyEngine && !isThirdPartyOoc)
                      TextComposerDeckStagedBar(
                        stagedActions: widget.data.stagedDeckActions,
                        pendingDiscards: widget.data.pendingDeckDiscards,
                        onUnstageItem: (tabId, itemId) =>
                            widget.actions.onUnstageDeckItem?.call(
                              tabId,
                              itemId,
                            ),
                        onUndoDiscardItem: (tabId, itemId) =>
                            widget.actions.onUndoDiscardDeckItem?.call(
                              tabId,
                              itemId,
                            ),
                      ),
                    // 上层：全宽纯无框文本框（与下排完全融为单一磨砂面，零分层、零横线）
                    Focus(
                      onKeyEvent: (_, event) {
                        if (event is! KeyDownEvent) {
                          return KeyEventResult.ignored;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.tab) {
                          widget.actions.onCycleComposerMode();
                          return KeyEventResult.handled;
                        }
                        final isEnter =
                            event.logicalKey == LogicalKeyboardKey.enter ||
                            event.logicalKey == LogicalKeyboardKey.numpadEnter;
                        if (!isEnter) return KeyEventResult.ignored;
                        final ctrl =
                            HardwareKeyboard.instance.isControlPressed ||
                            HardwareKeyboard.instance.isMetaPressed;
                        final shift = HardwareKeyboard.instance.isShiftPressed;
                        if (ctrl ||
                            (((isAdv && activeMode != TextComposerMode.story) ||
                                    isThirdPartyOoc) &&
                                !shift)) {
                          _submit();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 13, 16, 5),
                        child: TextField(
                          key: const Key('text-studio-composer-input'),
                          controller: _controller,
                          focusNode: _focusNode,
                          minLines: 2,
                          maxLines: 5,
                          style: UiText.sans(13.5, color: c.ink, height: 1.62),
                          decoration: uiBareDecoration(
                            hintText: _placeholder(context, activeMode),
                            hintStyle: UiText.sans(
                              13.5,
                              color: c.faint,
                              height: 1.62,
                            ),
                          ),
                        ),
                      ),
                    ),

                    // 下层：方案 C 右重心极简动作条（完全透明融入单层磨砂壳，无顶线）
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 10, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 4,
                                children: [
                                  TextStudioContextCapsule(
                                    assembly: ctx,
                                    thirdPartyStats: tpStats,
                                    totalTok: totalTok,
                                    budgetTok: budgetTok,
                                    compactionThreshold:
                                        story.isThirdPartyEngine &&
                                            story.params.autoCompact
                                        ? story.params.autoCompactThreshold
                                        : null,
                                    onTap: widget.onOpenContextModal,
                                  ),
                                  if (story.isThirdPartyEngine)
                                    TextProactiveControlButton(
                                      proactiveEnabled: story.proactiveEnabled,
                                      idleFallbackEnabled:
                                          story.idleFallbackEnabled,
                                      idleFallbackSeconds:
                                          story.idleFallbackSeconds,
                                      burstCount: story.proactiveBurstCount,
                                      onUpdateSettings: ({
                                        proactiveEnabled,
                                        idleFallbackEnabled,
                                        idleFallbackSeconds,
                                      }) => widget
                                          .actions
                                          .onUpdateProactiveSettings
                                          ?.call(
                                            proactiveEnabled: proactiveEnabled,
                                            idleFallbackEnabled:
                                                idleFallbackEnabled,
                                            idleFallbackSeconds:
                                                idleFallbackSeconds,
                                          ),
                                    ),
                                  if (story.isThirdPartyEngine &&
                                      !isThirdPartyOoc &&
                                      story.actionDeck?.isVisible == true)
                                    TextActionDeckControlButton(
                                      deck: story.actionDeck,
                                      stagedActions:
                                          widget.data.stagedDeckActions,
                                      pendingDiscards:
                                          widget.data.pendingDeckDiscards,
                                      onToggleStageItem: (tabId, itemId) =>
                                          widget.actions.onToggleStageDeckItem
                                              ?.call(tabId, itemId),
                                      onDiscardItem: (tabId, itemId) => widget
                                          .actions
                                          .onDiscardDeckItem
                                          ?.call(tabId, itemId),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (widget.data.generating &&
                              widget.data.tokensPerSecond > 0)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Text(
                                '${widget.data.tokensPerSecond.toStringAsFixed(1)} t/s',
                                key: const Key('text-studio-tps-label'),
                                style: UiText.mono(11, color: c.faint),
                              ),
                            ),
                          if (modes.length > 1) ...[
                            _ComposerModeDropdownButton(
                              modes: modes,
                              activeMode: activeMode,
                              isThirdParty: story.isThirdPartyEngine,
                              useBlur: useBlur,
                              labelOf: (m) => _modeLabel(context, m),
                              onSelect: widget.actions.onSetComposerMode,
                            ),
                            const SizedBox(width: 7),
                          ],
                          _ComposerRoundSendButton(
                            key: const Key('text-studio-generate-btn'),
                            mode: activeMode,
                            isThirdParty: story.isThirdPartyEngine,
                            generating: widget.data.generating,
                            tooltip: () {
                              final lbl = _actionButtonLabel(
                                context,
                                activeMode,
                              );
                              final hint = _actionShortcutHint(
                                isAdv,
                                activeMode,
                              );
                              return hint != null ? '$lbl ($hint)' : lbl;
                            }(),
                            onTap: _submit,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<TextAdventureSuggestion> _effectiveAdventureSuggestions(
    TextStory story,
    TextComposerMode scopedMode,
  ) {
    final matched = story.suggestions
        .where((s) => s.mode == scopedMode)
        .toList();
    if (matched.isNotEmpty) return matched;
    return _defaultAdventureSuggestions(story)
        .where((s) => s.mode == scopedMode)
        .toList();
  }

  List<TextAdventureSuggestion> _defaultAdventureSuggestions(TextStory story) {
    final hasCjk = RegExp(r'[\u4E00-\u9FFF]').hasMatch(
      '${story.title}${story.excerpt}',
    );
    if (hasCjk) {
      return const [
        TextAdventureSuggestion(
          mode: TextComposerMode.doAction,
          label: '仔细观察四周',
          text: '放慢呼吸环顾四周，借着光线仔细辨认环境中的细节、声响来源与异常痕迹',
        ),
        TextAdventureSuggestion(
          mode: TextComposerMode.doAction,
          label: '清点物品前行',
          text: '低头检查一遍随身物品与状态，确认无误后保持戒备向前试探',
        ),
        TextAdventureSuggestion(
          mode: TextComposerMode.doAction,
          label: '放轻脚步靠近',
          text: '压低呼吸放轻脚步，借着掩体缓缓靠近那处引人注意的动静',
        ),
        TextAdventureSuggestion(
          mode: TextComposerMode.sayAction,
          label: '出声试探',
          text: '有人在附近吗？别躲在暗处了，出来谈谈。',
        ),
        TextAdventureSuggestion(
          mode: TextComposerMode.sayAction,
          label: '轻声询问状况',
          text: '打扰一下，能告诉我这里刚才发生了什么吗？',
        ),
        TextAdventureSuggestion(
          mode: TextComposerMode.sayAction,
          label: '表明来意沟通',
          text: '我没有恶意，只是想弄清楚眼前的状况，我们可以先聊聊。',
        ),
      ];
    }
    return const [
      TextAdventureSuggestion(
        mode: TextComposerMode.doAction,
        label: 'Inspect surroundings',
        text: 'Pause to scan the area closely, checking shadows, tracks, and any unusual details nearby',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.doAction,
        label: 'Check gear & advance',
        text: 'Check your carried gear to make sure everything is ready, then edge cautiously forward',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.doAction,
        label: 'Move closer quietly',
        text: 'Steady your breathing and step lightly toward the point of interest while staying alert',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.sayAction,
        label: 'Call out cautiously',
        text: 'Is anyone out there? Step into the light and show yourself.',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.sayAction,
        label: 'Ask what happened',
        text: 'Excuse me—could you tell me what just happened here?',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.sayAction,
        label: 'State your intent',
        text: 'I mean no harm. I just want to understand the situation before doing anything else.',
      ),
    ];
  }
}

/// B10-5：底栏模式动态像素微矩阵图标（19px · 7×7 粗颗粒）。
/// 自动遵守系统减少动态效果、TickerMode 与桌面窗口可见性；静止态冻结在干净的均衡帧。
class _ComposerModePixelIcon extends StatefulWidget {
  const _ComposerModePixelIcon({
    required this.mode,
    this.size = 19,
  });

  final TextComposerMode mode;
  final double size;

  @override
  State<_ComposerModePixelIcon> createState() => _ComposerModePixelIconState();
}

class _ComposerModePixelIconState extends State<_ComposerModePixelIcon>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;
  ValueListenable<bool>? _visibility;
  var _still = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visibility = AppVisibilityScope.maybeOf(context);
    if (_visibility != visibility) {
      _visibility?.removeListener(_onVisibilityChanged);
      _visibility = visibility;
      visibility?.addListener(_onVisibilityChanged);
    }
    _syncAnimation();
  }

  void _onVisibilityChanged() {
    if (!mounted) return;
    _syncAnimation();
  }

  void _syncAnimation() {
    final still =
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled ||
        _visibility?.value == false;
    _still = still;
    if (still) {
      _ctrl?.stop();
    } else {
      _ctrl ??= AnimationController(
        vsync: this,
        duration: const Duration(seconds: 60),
      );
      if (!_ctrl!.isAnimating) {
        _ctrl!.repeat();
      }
    }
  }

  @override
  void dispose() {
    _visibility?.removeListener(_onVisibilityChanged);
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final ctrl = _ctrl;
    final Color tint = switch (widget.mode) {
      TextComposerMode.sayAction =>
        c.dark ? const Color(0xFFE5B352) : const Color(0xFFB57810),
      TextComposerMode.ooc => c.evo,
      _ => c.ink,
    };

    Widget paintAt(double seconds) => CustomPaint(
      key: Key('text-studio-mode-pixel-icon-${widget.mode.name}'),
      size: Size.square(widget.size),
      painter: _ComposerModePixelPainter(
        mode: widget.mode,
        color: tint,
        seconds: seconds,
      ),
    );

    if (_still || ctrl == null) {
      return paintAt(0.52);
    }
    return AnimatedBuilder(
      animation: ctrl,
      builder: (_, _) => paintAt(ctrl.value * 60.0),
    );
  }
}

class _ComposerModePixelPainter extends CustomPainter {
  const _ComposerModePixelPainter({
    required this.mode,
    required this.color,
    required this.seconds,
  });

  final TextComposerMode mode;
  final Color color;
  final double seconds;

  @override
  void paint(Canvas canvas, Size size) {
    const n = 7;
    const pad = 0.5;
    final cell = (size.width - pad * 2) / n;
    final gap = math.max(0.5, cell * 0.14);
    final sq = math.max(1.0, cell - gap);
    final paint = Paint()..style = PaintingStyle.fill;

    void dot(int row, int col, double alpha) {
      if (alpha <= 0.01) return;
      paint.color = color.withValues(alpha: alpha.clamp(0.0, 1.0));
      final x = pad + col * cell + gap / 2;
      final y = pad + row * cell + gap / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, sq, sq),
          const Radius.circular(0.45),
        ),
        paint,
      );
    }

    switch (mode) {
      case TextComposerMode.sayAction:
        for (var r = 0; r < n; r++) {
          for (var col = 0; col < n; col++) {
            final isBorder =
                ((r == 0 || r == 4) && col >= 1 && col <= 5) ||
                ((r >= 1 && r <= 3) && (col == 0 || col == 6)) ||
                (r == 5 && col == 1) ||
                (r == 6 && col == 0);
            if (isBorder) {
              dot(r, col, 0.58);
            } else if (r == 2 && (col == 2 || col == 3 || col == 4)) {
              final idx = col - 2;
              final a =
                  0.25 + 0.75 * (0.5 + 0.5 * math.sin(seconds * 3.8 - idx * 0.9));
              dot(r, col, a);
            }
          }
        }
      case TextComposerMode.ooc:
        for (var r = 0; r < n; r++) {
          for (var col = 0; col < n; col++) {
            final dr = (r - 3).abs();
            final dc = (col - 3).abs();
            if (dr + dc <= 1) {
              dot(
                r,
                col,
                0.80 + 0.20 * (0.5 + 0.5 * math.sin(seconds * 2.6)),
              );
            } else if ((dr == 0 && dc == 2) || (dc == 0 && dr == 2)) {
              dot(
                r,
                col,
                0.50 + 0.46 * (0.5 + 0.5 * math.sin(seconds * 2.6 - 0.9)),
              );
            } else if ((dr == 0 && dc == 3) || (dc == 0 && dr == 3)) {
              dot(
                r,
                col,
                0.24 + 0.70 * (0.5 + 0.5 * math.sin(seconds * 2.6 - 1.8)),
              );
            } else if (dr == 2 && dc == 2) {
              dot(
                r,
                col,
                0.14 + 0.36 * (0.5 + 0.5 * math.sin(seconds * 2.6 - 2.3)),
              );
            }
          }
        }
      default:
        for (var r = 0; r < n; r++) {
          for (var col = 0; col < n; col++) {
            final isLeft =
                (r == 3 && col == 2) ||
                ((r == 2 || r == 4) && col == 1) ||
                ((r == 1 || r == 5) && col == 0);
            final isRight =
                (r == 3 && col == 6) ||
                ((r == 2 || r == 4) && col == 5) ||
                ((r == 1 || r == 5) && col == 4);
            if (isLeft) {
              dot(
                r,
                col,
                0.32 + 0.68 * (0.5 + 0.5 * math.sin(seconds * 3.0)),
              );
            } else if (isRight) {
              dot(
                r,
                col,
                0.32 + 0.68 * (0.5 + 0.5 * math.sin(seconds * 3.0 - 1.15)),
              );
            }
          }
        }
    }
  }

  @override
  bool shouldRepaint(covariant _ComposerModePixelPainter oldDelegate) =>
      oldDelegate.mode != mode ||
      oldDelegate.color != color ||
      oldDelegate.seconds != seconds;
}

class _SuggestionStrip extends StatefulWidget {
  const _SuggestionStrip({
    super.key,
    required this.child,
    this.maskKey = const Key('text-studio-suggestions-scroll'),
  });

  final Widget child;
  final Key? maskKey;

  @override
  State<_SuggestionStrip> createState() => _SuggestionStripState();
}

class _SuggestionStripState extends State<_SuggestionStrip> {
  final _scroll = ScrollController(keepScrollOffset: false);
  var _edges = (before: false, after: false);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _updateEdges(_scroll.position));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _updateEdges(ScrollMetrics metrics) {
    final edges = (
      before: metrics.extentBefore > 0.5,
      after: metrics.extentAfter > 0.5,
    );
    if (edges != _edges) setState(() => _edges = edges);
  }

  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.kind != PointerDeviceKind.mouse ||
        event.scrollDelta.dx != 0 ||
        event.scrollDelta.dy == 0) {
      return;
    }
    final position = _scroll.position;
    final delta = event.scrollDelta.dy;
    if (delta < 0 ? position.extentBefore <= 0 : position.extentAfter <= 0) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => position.pointerScroll(delta),
    );
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    return Listener(
      onPointerSignal: _onWheel,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) {
          _updateEdges(notification.metrics);
          return false;
        },
        child: ShaderMask(
          key: widget.maskKey,
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) {
            final fade = (14 / bounds.width).clamp(0.0, 0.5);
            return LinearGradient(
              begin: AlignmentDirectional.centerStart,
              end: AlignmentDirectional.centerEnd,
              colors: [
                _edges.before ? Colors.transparent : Colors.black,
                Colors.black,
                Colors.black,
                _edges.after ? Colors.transparent : Colors.black,
              ],
              stops: [0, fade, 1 - fade, 1],
            ).createShader(bounds, textDirection: direction);
          },
          child: SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _SuggestionRefreshBtn extends StatefulWidget {
  const _SuggestionRefreshBtn({
    required this.loading,
    required this.tooltip,
    required this.onTap,
  });

  final bool loading;
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_SuggestionRefreshBtn> createState() => _SuggestionRefreshBtnState();
}

class _SuggestionRefreshBtnState extends State<_SuggestionRefreshBtn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin;
  var _hover = false;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
    if (widget.loading) _spin.repeat();
  }

  @override
  void didUpdateWidget(covariant _SuggestionRefreshBtn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.loading && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!widget.loading && _spin.isAnimating) {
      _spin
        ..stop()
        ..reset();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: widget.loading
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          key: const Key('text-studio-refresh-suggestions'),
          behavior: HitTestBehavior.opaque,
          onTap: widget.loading ? null : widget.onTap,
          child: Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? c.hover : Colors.transparent,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(
                color: _hover ? c.border : Colors.transparent,
              ),
            ),
            child: RotationTransition(
              turns: _spin,
              child: Icon(
                Icons.refresh_rounded,
                size: 13.5,
                color: widget.loading || _hover ? c.ink : c.faint,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 悬浮在输入框正上方的磨砂「↓ 滚动到底部」胶囊（仅在向上翻阅距底超过阈值时显示）。
class _ScrollToBottomPill extends StatefulWidget {
  const _ScrollToBottomPill({
    required this.label,
    required this.useBlur,
    required this.onTap,
  });

  final String label;
  final bool useBlur;
  final VoidCallback onTap;

  @override
  State<_ScrollToBottomPill> createState() => _ScrollToBottomPillState();
}

class _ScrollToBottomPillState extends State<_ScrollToBottomPill> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final content = Container(
      height: 27,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: TextStudioGlassStyle.pillFill(c, frosted: widget.useBlur),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: _hover ? c.strong : TextStudioGlassStyle.rim(c),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 14,
            color: c.ink,
          ),
          Text(
            widget.label,
            style: UiText.sans(11.5, weight: FontWeight.w500, color: c.ink),
          ),
        ],
      ),
    );

    final shell = ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: widget.useBlur
          ? BackdropFilter(
              filter: buildTextStudioGlassFilter(sigma: 18, saturation: 1.48),
              child: content,
            )
          : content,
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: const Key('text-studio-scroll-to-bottom-btn'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedSlide(
          duration: const Duration(milliseconds: 120),
          offset: _hover ? const Offset(0, -0.04) : Offset.zero,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              boxShadow: TextStudioGlassStyle.pillShadows(c),
            ),
            child: shell,
          ),
        ),
      ),
    );
  }
}

/// 方案 C 右侧紧凑模式下拉触发器与悬浮磨砂菜单（兼容第三方 3 模式与官方 NAI 模式；Tab 键仍瞬间轮切）。
class _ComposerModeDropdownButton extends StatefulWidget {
  const _ComposerModeDropdownButton({
    required this.modes,
    required this.activeMode,
    required this.isThirdParty,
    required this.useBlur,
    required this.labelOf,
    required this.onSelect,
  });

  final List<TextComposerMode> modes;
  final TextComposerMode activeMode;
  final bool isThirdParty;
  final bool useBlur;
  final String Function(TextComposerMode mode) labelOf;
  final ValueChanged<TextComposerMode> onSelect;

  @override
  State<_ComposerModeDropdownButton> createState() =>
      _ComposerModeDropdownButtonState();
}

class _ComposerModeDropdownButtonState
    extends State<_ComposerModeDropdownButton> {
  final _anchorKey = GlobalKey();
  OverlayEntry? _overlay;
  var _hover = false;

  bool get _open => _overlay != null;

  @override
  void dispose() {
    _closeOverlay(notify: false);
    super.dispose();
  }

  void _closeOverlay({bool notify = true}) {
    _overlay?.remove();
    _overlay = null;
    if (notify && mounted) setState(() {});
  }

  void _toggleOverlay() {
    if (_open) {
      _closeOverlay();
      return;
    }
    final box = _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final overlay = Overlay.of(context);
    final pos = box.localToGlobal(Offset.zero);
    final screen = MediaQuery.sizeOf(context);
    const popW = 216.0;
    final left = (pos.dx + box.size.width - popW)
        .clamp(12.0, math.max(12.0, screen.width - popW - 12.0))
        .toDouble();
    final bottom = (screen.height - pos.dy + 8.0)
        .clamp(12.0, math.max(12.0, screen.height - 96.0))
        .toDouble();

    _overlay = OverlayEntry(
      builder: (overlayCtx) {
        final c = overlayCtx.ui;
        final l = overlayCtx.l10n;
        final panelContent = Container(
          width: popW,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: TextStudioGlassStyle.pillFill(c, frosted: widget.useBlur),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: TextStudioGlassStyle.rim(c)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final m in widget.modes)
                _ModePopoverItem(
                  key: Key('text-studio-mode-opt-${m.name}'),
                  mode: m,
                  iconColor: _colorForMode(c, m, isThirdParty: widget.isThirdParty),
                  label: widget.labelOf(m),
                  subtitle: _descForMode(l, m),
                  selected: m == widget.activeMode,
                  onTap: () {
                    _closeOverlay();
                    widget.onSelect(m);
                  },
                ),
            ],
          ),
        );

        final clippedPanel = ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: widget.useBlur
              ? BackdropFilter(
                  filter: buildTextStudioGlassFilter(
                    sigma: 22,
                    saturation: 1.56,
                  ),
                  child: panelContent,
                )
              : panelContent,
        );

        return FocusScope(
          autofocus: true,
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): _closeOverlay,
            },
            child: Focus(
              autofocus: true,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: _closeOverlay,
                    ),
                  ),
                  Positioned(
                    left: left,
                    bottom: bottom,
                    child: Material(
                      type: MaterialType.transparency,
                      child: DecoratedBox(
                        key: const Key('text-studio-composer-mode-popover'),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: TextStudioGlassStyle.composerShadows(c),
                        ),
                        child: clippedPanel,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_overlay!);
    setState(() {});
  }

  static Color _colorForMode(
    UiColors c,
    TextComposerMode mode, {
    required bool isThirdParty,
  }) => switch (mode) {
    TextComposerMode.sayAction => c.warn,
    TextComposerMode.ooc => isThirdParty ? c.evo : c.accent,
    TextComposerMode.instruct => c.accent,
    TextComposerMode.doAction || TextComposerMode.story => c.ink,
  };

  static String _descForMode(AppLocalizations l, TextComposerMode mode) =>
      switch (mode) {
        TextComposerMode.doAction => l.textStudio_modeDescDo,
        TextComposerMode.sayAction => l.textStudio_modeDescSay,
        TextComposerMode.ooc => l.textStudio_modeDescOoc,
        TextComposerMode.story => l.textStudio_modeDescStory,
        TextComposerMode.instruct => l.textStudio_modeDescInstruct,
      };

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final tint = _colorForMode(
      c,
      widget.activeMode,
      isThirdParty: widget.isThirdParty,
    );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: const Key('text-studio-composer-mode-trigger'),
        behavior: HitTestBehavior.opaque,
        onTap: _toggleOverlay,
        child: Container(
          key: _anchorKey,
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: (_hover || _open)
                ? TextStudioGlassStyle.segHoverFill(c)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: (_hover || _open)
                  ? TextStudioGlassStyle.rim(c)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              _ComposerModeMenuIcon(
                mode: widget.activeMode,
                color: tint,
                size: 14,
              ),
              Text(
                widget.labelOf(widget.activeMode),
                style: UiText.sans(12, weight: FontWeight.w500, color: tint),
              ),
              Text(
                'Tab',
                style: UiText.mono(10, color: c.faint),
              ),
              Icon(
                _open
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 14,
                color: c.faint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 方案 C 模式触发器与浮层菜单专属微矩阵图标（直接承接上方 `_ComposerModePixelIcon` 的 7×7 意象：
/// 行动双折角 `»` · 对话三点气泡 · 幕后四芒星火花 · 续写书页行 · 指令 `>_`，经小尺寸静态精修，零 Ticker）。
class _ComposerModeMenuIcon extends StatelessWidget {
  const _ComposerModeMenuIcon({
    required this.mode,
    required this.color,
    this.size = 15,
  });

  final TextComposerMode mode;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _ComposerModeMenuIconPainter(mode: mode, color: color),
    ),
  );
}

class _ComposerModeMenuIconPainter extends CustomPainter {
  const _ComposerModeMenuIconPainter({
    required this.mode,
    required this.color,
  });

  final TextComposerMode mode;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const n = 7;
    const pad = 0.5;
    final cell = (size.width - pad * 2) / n;
    final gap = math.max(0.32, cell * 0.14);
    final sq = math.max(1.0, cell - gap);
    final paint = Paint()..style = PaintingStyle.fill;

    void dot(int row, int col, double alpha, {double dxCells = 0}) {
      if (alpha <= 0.01) return;
      paint.color = color.withValues(alpha: alpha.clamp(0.0, 1.0));
      final x = pad + (col + dxCells) * cell + gap / 2;
      final y = pad + row * cell + gap / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, sq, sq),
          const Radius.circular(0.42),
        ),
        paint,
      );
    }

    switch (mode) {
      case TextComposerMode.sayAction:
        // 承接动态对白气泡：加深轮廓便于 14–16px 亮/暗清晰识别 + 三点渐隐涟漪
        for (var r = 0; r < n; r++) {
          for (var col = 0; col < n; col++) {
            final isBorder =
                ((r == 0 || r == 4) && col >= 1 && col <= 5) ||
                ((r >= 1 && r <= 3) && (col == 0 || col == 6)) ||
                (r == 5 && col == 1) ||
                (r == 6 && col == 0);
            if (isBorder) {
              dot(r, col, 0.86);
            }
          }
        }
        dot(2, 2, 1.0);
        dot(2, 3, 0.72);
        dot(2, 4, 0.44);
      case TextComposerMode.ooc:
        // 承接动态幕后四芒星火花：中心高亮 + 四向射线柔和衰减 + 微弱斜角星屑
        for (var r = 0; r < n; r++) {
          for (var col = 0; col < n; col++) {
            final dr = (r - 3).abs();
            final dc = (col - 3).abs();
            if (dr == 0 && dc == 0) {
              dot(r, col, 1.0);
            } else if (dr + dc == 1) {
              dot(r, col, 0.86);
            } else if ((dr == 0 && dc == 2) || (dc == 0 && dr == 2)) {
              dot(r, col, 0.58);
            } else if ((dr == 0 && dc == 3) || (dc == 0 && dr == 3)) {
              dot(r, col, 0.28);
            } else if (dr == 1 && dc == 1) {
              dot(r, col, 0.24);
            }
          }
        }
      case TextComposerMode.story:
        // 书页续写行 + 末行笔尖光标
        for (var col = 0; col <= 5; col++) {
          dot(1, col, 0.88);
        }
        for (var col = 0; col <= 6; col++) {
          dot(3, col, 0.76);
        }
        for (var col = 0; col <= 3; col++) {
          dot(5, col, 0.76);
        }
        dot(5, 5, 1.0);
      case TextComposerMode.instruct:
        // 指令终端 `>_`
        dot(1, 0, 0.96);
        dot(2, 1, 0.96);
        dot(3, 2, 0.96);
        dot(4, 1, 0.96);
        dot(5, 0, 0.96);
        dot(5, 3, 0.64);
        dot(5, 4, 0.64);
        dot(5, 5, 0.64);
      case TextComposerMode.doAction:
        // 承接动态双折角 `»`：紧凑排布并水平居中，前锋折角高亮、尾随折角微淡营造前进势能
        const trailPts = [(1, 0), (2, 1), (3, 2), (4, 1), (5, 0)];
        const leadPts = [(1, 3), (2, 4), (3, 5), (4, 4), (5, 3)];
        for (final (r, col) in trailPts) {
          dot(r, col, 0.48, dxCells: 0.5);
        }
        for (final (r, col) in leadPts) {
          dot(r, col, 0.98, dxCells: 0.5);
        }
    }
  }

  @override
  bool shouldRepaint(covariant _ComposerModeMenuIconPainter oldDelegate) =>
      oldDelegate.mode != mode || oldDelegate.color != color;
}

class _ModePopoverItem extends StatefulWidget {
  const _ModePopoverItem({
    super.key,
    required this.mode,
    required this.iconColor,
    required this.label,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final TextComposerMode mode;
  final Color iconColor;
  final String label;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ModePopoverItem> createState() => _ModePopoverItemState();
}

class _ModePopoverItemState extends State<_ModePopoverItem> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final bg = widget.selected
        ? (c.dark
              ? TextStudioGlassStyle.segActiveFill(c)
              : const Color(0x100F172A))
        : (_hover ? TextStudioGlassStyle.segHoverFill(c) : Colors.transparent);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: 9,
            children: [
              _ComposerModeMenuIcon(
                mode: widget.mode,
                color: widget.iconColor,
                size: 15.5,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.label,
                      style: UiText.sans(
                        12,
                        weight: widget.selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: c.ink,
                      ),
                    ),
                    Text(
                      widget.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(10.5, color: c.faint),
                    ),
                  ],
                ),
              ),
              if (widget.selected)
                Icon(Icons.check_rounded, size: 13.5, color: c.accent),
            ],
          ),
        ),
      ),
    );
  }
}

/// 方案 C 32×32 语义圆形发送 / 停止按钮（按模式自动切换单色 / 暖金 / 导演紫 / 停止红）。
class _ComposerRoundSendButton extends StatefulWidget {
  const _ComposerRoundSendButton({
    super.key,
    required this.mode,
    required this.isThirdParty,
    required this.generating,
    required this.tooltip,
    required this.onTap,
  });

  final TextComposerMode mode;
  final bool isThirdParty;
  final bool generating;
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_ComposerRoundSendButton> createState() =>
      _ComposerRoundSendButtonState();
}

class _ComposerRoundSendButtonState extends State<_ComposerRoundSendButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final Color bg;
    final Color fg;
    Border? border;
    List<BoxShadow>? shadows;

    if (widget.generating) {
      bg = Color.alphaBlend(
        c.error.withValues(alpha: c.dark ? 0.18 : 0.12),
        c.control,
      );
      fg = c.error;
      border = Border.all(color: c.error.withValues(alpha: 0.44));
    } else {
      shadows = const [
        BoxShadow(
          color: Color(0x38000000),
          blurRadius: 10,
          offset: Offset(0, 2),
        ),
      ];
      switch (widget.mode) {
        case TextComposerMode.sayAction:
          bg = c.dark ? const Color(0xEBF1A10D) : const Color(0xFFC47600);
          fg = c.dark ? const Color(0xFF171204) : Colors.white;
        case TextComposerMode.ooc when widget.isThirdParty:
          bg = c.dark ? const Color(0xEB9E8CFC) : const Color(0xFF6E56CF);
          fg = c.dark ? const Color(0xFF130E24) : Colors.white;
        case TextComposerMode.ooc:
        case TextComposerMode.instruct:
          bg = c.accent;
          fg = Colors.white;
        case TextComposerMode.doAction:
        case TextComposerMode.story:
          bg = c.dark ? const Color(0xFFEDEDED) : const Color(0xFF171717);
          fg = c.dark ? const Color(0xFF111111) : Colors.white;
      }
    }

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedScale(
            duration: const Duration(milliseconds: 120),
            scale: _hover ? 1.05 : 1.0,
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bg,
                shape: BoxShape.circle,
                border: border,
                boxShadow: shadows,
              ),
              child: Icon(
                widget.generating
                    ? Icons.stop_rounded
                    : Icons.arrow_upward_rounded,
                size: widget.generating ? 15.5 : 17,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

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
                  Icon(
                    icon,
                    size: 14,
                    color: excluded ? c.faint : c.muted,
                  ),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        12,
                        color: excluded ? c.faint : c.ink,
                      ).copyWith(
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

          return AlertDialog(
            key: Key('story-pack-tune-dialog-${group.id}'),
            backgroundColor: c.raised,
            title: Row(
              spacing: 8,
              children: [
                TextCodexIcon(
                  group.isLightweightLorebook
                      ? TextCodexIconKind.lightLorebook
                      : TextCodexIconKind.worldProject,
                  size: 16,
                  color: c.muted,
                ),
                Flexible(
                  child: Text(
                    group.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      14,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
                if (exCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE5A00D).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '已微调 · 移除 $exCount 项',
                      style: UiText.sans(
                        10,
                        weight: FontWeight.w600,
                        color: const Color(0xFFF5C76B),
                      ),
                    ),
                  ),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '在这里临时移出本会话不需要的素材或词条。改动仅作用于当前会话，设定库母包保持原样。',
                        style: UiText.sans(11.5, color: c.muted, height: 1.45),
                      ),
                      const SizedBox(height: 12),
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
                            onToggle: () =>
                                widget.actions.onToggleStoryGroupExclusion
                                    ?.call(
                                      liveStory.id,
                                      group.id,
                                      backdropId: b.id,
                                    ),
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
                            onToggle: () =>
                                widget.actions.onToggleStoryGroupExclusion
                                    ?.call(
                                      liveStory.id,
                                      group.id,
                                      audioId: a.id,
                                    ),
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
                              onToggle: () =>
                                  widget.actions.onToggleStoryGroupExclusion
                                      ?.call(
                                        liveStory.id,
                                        group.id,
                                        personaId: pid,
                                      ),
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
                                widget.actions.onToggleStoryGroupExclusion
                                    ?.call(
                                      liveStory.id,
                                      group.id,
                                      lorebookId: entry.id,
                                    ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  widget.actions.onToggleStoryLoreGroup?.call(
                    liveStory.id,
                    group.id,
                  );
                  Navigator.pop(ctx);
                },
                child: Text('取消挂载', style: TextStyle(color: c.error)),
              ),
              if (exCount > 0)
                TextButton(
                  key: const Key('story-pack-tune-restore-btn'),
                  onPressed: () {
                    widget.actions.onResetStoryGroupExclusions?.call(
                      liveStory.id,
                      group.id,
                    );
                    setDialog(() {});
                  },
                  child: const Text('恢复默认'),
                ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('完成'),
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
                0 => story.isThirdPartyEngine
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

  Widget _buildBoardTab(
    UiColors c,
    AppLocalizations l,
    TextStory story,
  ) {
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
        if (widget.actions.onBindStoryPersona != null ||
            personas.isNotEmpty)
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
                    child: TextCodexIcon.personas(
                      size: 14,
                      color: c.muted,
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        activePersona != null ? activePersona.name : '未绑定主角',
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
                            : '首轮及变更时自动同步主角档案与 {{user}}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(10.5, color: c.faint),
                      ),
                    ],
                  ),
                ),
                if (widget.actions.onBindStoryPersona != null)
                  PopupMenuButton<String>(
                    tooltip: '切换或新建主角档案',
                    color: c.raised,
                    onSelected: (val) {
                      if (val == '__create__') {
                        _openPersonaDialog();
                      } else if (val == '__clear__') {
                        widget.actions.onBindStoryPersona!(story.id, null);
                      } else {
                        widget.actions.onBindStoryPersona!(story.id, val);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem<String>(
                        value: '__clear__',
                        child: Text(
                          '不绑定主角',
                          style: UiText.sans(12, color: c.muted),
                        ),
                      ),
                      for (final p in personas.where((e) => !e.isEntity))
                        PopupMenuItem<String>(
                          value: p.id,
                          child: Row(
                            children: [
                              if (p.id == story.personaId)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: Icon(
                                    Icons.check,
                                    size: 14,
                                    color: c.accent,
                                  ),
                                ),
                              Expanded(
                                child: Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.sans(12, color: c.ink),
                                ),
                              ),
                              if (p.isDefault)
                                Text(
                                  '默认',
                                  style: UiText.sans(10, color: c.faint),
                                ),
                            ],
                          ),
                        ),
                      if (widget.actions.onCreatePersona != null) ...[
                        const PopupMenuDivider(),
                        PopupMenuItem<String>(
                          value: '__create__',
                          child: Row(
                            spacing: 6,
                            children: [
                              Icon(Icons.add, size: 14, color: c.accent),
                              Text(
                                '新建主角档案…',
                                style: UiText.sans(
                                  12,
                                  weight: FontWeight.w600,
                                  color: c.accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: c.control,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: c.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 3,
                        children: [
                          Text(
                            '切换',
                            style: UiText.sans(10.5, color: c.muted),
                          ),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 13,
                            color: c.muted,
                          ),
                        ],
                      ),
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
        if (cards.isEmpty)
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
                Icon(Icons.dashboard_customize_outlined, size: 22, color: c.faint),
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
                  onTap: () => setState(
                    () => _boardNotesExpanded = !notesOpen,
                  ),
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

  Widget _buildMemoryTab(
    UiColors c,
    AppLocalizations l,
    TextStory story,
  ) {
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
    final sections = <({String key, String label, List<TextLorebookEntry> items})>[];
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
                    () => _loreCategoryFilter = activeCatFilter == ''
                        ? null
                        : '',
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
                                color: _sharedGroupsExpanded
                                    ? c.ink
                                    : c.faint,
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
                                          ? () => widget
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

  Future<void> _openSaveCurrentPresetDialog(TextGenerationParams current) async {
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
              Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(
                  color: c.control,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: c.border),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: const Key('text-studio-suggestions-model-dropdown'),
                    value: effectiveModelKey,
                    isExpanded: true,
                    dropdownColor: c.raised,
                    style: UiText.sans(11.5, color: c.ink),
                    icon: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: c.muted,
                    ),
                    items: [
                      DropdownMenuItem(
                        value: '',
                        child: Text(
                          l.textStudio_suggestionsFollowCurrent,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      for (final m in models)
                        DropdownMenuItem(
                          value: m.selectionKey,
                          child: Text(
                            '${m.displayName} · ${m.badge}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      widget.actions.onUpdateReadingPrefs(
                        prefs.copyWith(suggestionsModelKey: v),
                      );
                    },
                  ),
                ),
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
              Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(
                  color: c.control,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: c.border),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: const Key('text-studio-suggestions-effort-dropdown'),
                    value: currentEffort,
                    isExpanded: true,
                    dropdownColor: c.raised,
                    style: UiText.sans(11.5, color: c.ink),
                    icon: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: c.muted,
                    ),
                    items: [
                      for (final e in effortItems)
                        DropdownMenuItem(
                          value: e,
                          child: Text(
                            effortLabel(e),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      widget.actions.onUpdateReadingPrefs(
                        prefs.copyWith(suggestionsReasoningEffort: v),
                      );
                    },
                  ),
                ),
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
                    Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      decoration: BoxDecoration(
                        color: c.control,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: c.border),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          key: const Key('text-studio-scene-forge-model-dropdown'),
                          value: effectiveForgeKey,
                          isExpanded: true,
                          dropdownColor: c.raised,
                          style: UiText.sans(11.5, color: c.ink),
                          icon: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: c.muted,
                          ),
                          items: [
                            DropdownMenuItem(
                              value: '',
                              child: Text(
                                l.textStudio_suggestionsFollowCurrent,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            for (final m in thirdPartyModels)
                              DropdownMenuItem(
                                value: m.selectionKey,
                                child: Text(
                                  '${m.displayName} (${m.badge})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            widget.actions.onUpdateReadingPrefs(
                              prefs.copyWith(sceneForgeModelKey: v),
                            );
                          },
                        ),
                      ),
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
                          style: UiText.sans(10.5, color: c.faint, height: 1.45),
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
                          style: UiText.sans(10.5, color: c.faint, height: 1.45),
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
                p.copyWith(
                  sendThirdPartySampling: !p.sendThirdPartySampling,
                ),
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
                      onChanged: (v) => widget.actions.onUpdateParams(
                        p.copyWith(topP: v),
                      ),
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
                        maxTokens: ((v / 32).round() * 32).clamp(
                          80,
                          maxLimit,
                        ),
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
                  onChanged: (v) =>
                      widget.actions.onUpdateParams(p.copyWith(systemPrompt: v)),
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
              onTap: () => update(
                recursiveScanning: !story.loreRecursiveScanning,
              ),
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
            Text(
              '世界书 Token 预算上限',
              style: UiText.sans(11, color: c.faint),
            ),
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
      if (e.category.isNotEmpty && !widget.availableCategories.contains(e.category))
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
                    onTap: () =>
                        widget.onUpdate(e.copyWith(triggerMode: mode)),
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

/// 侧栏列表专用的克制单色微型开关（26×14，避免 10+ 个高饱和亮蓝大开关抢占视觉焦点）。
class _CompactMonoToggle extends StatelessWidget {
  const _CompactMonoToggle({required this.value});
  final bool value;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      width: 26,
      height: 14,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: value
            ? c.ink.withValues(alpha: c.dark ? .72 : .78)
            : c.control,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: value ? Colors.transparent : c.border,
          width: 0.8,
        ),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 140),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: value ? c.bg : c.muted,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

class _InlineMiniTag extends StatelessWidget {
  const _InlineMiniTag({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: selected ? c.raised : c.control.withValues(alpha: .7),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: selected ? c.strong : c.border),
        ),
        child: Text(
          label,
          style: UiText.sans(
            10,
            weight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? c.ink : c.muted,
          ),
        ),
      ),
    );
  }
}

// ==================== SHARED STUDIO PRIMITIVES ====================

/// 原型 `.st-field` 复刻：未聚焦无框纯底色，聚焦仅显示单层 1px 强调边框，彻底杜绝双层套框。
class TextStudioInputField extends StatefulWidget {
  const TextStudioInputField({
    super.key,
    required this.controller,
    this.hint,
    this.minLines = 1,
    this.maxLines = 1,
    this.mono = false,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String? hint;
  final int minLines;
  final int maxLines;
  final bool mono;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<TextStudioInputField> createState() => _TextStudioInputFieldState();
}

class _TextStudioInputFieldState extends State<TextStudioInputField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final multiline = widget.maxLines > 1 || widget.minLines > 1;
    final textStyle = widget.mono
        ? UiText.mono(12, color: c.ink, height: 1.5)
        : UiText.sans(12, color: c.ink, height: 1.55);

    return ListenableBuilder(
      listenable: _focus,
      builder: (context, child) {
        final focused = _focus.hasFocus;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: multiline
              ? const EdgeInsets.symmetric(horizontal: 9, vertical: 8)
              : const EdgeInsets.symmetric(horizontal: 9, vertical: 6.5),
          decoration: BoxDecoration(
            color: focused ? c.bg : c.control,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: focused ? c.accent : Colors.transparent,
            ),
          ),
          child: child,
        );
      },
      child: TextField(
        controller: widget.controller,
        focusNode: _focus,
        autofocus: widget.autofocus,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        style: textStyle,
        decoration: uiBareDecoration(
          hintText: widget.hint,
          hintStyle: textStyle.copyWith(color: c.faint),
        ),
      ),
    );
  }
}

class _LabeledDialogField extends StatelessWidget {
  const _LabeledDialogField({
    required this.label,
    required this.controller,
    this.autofocus = false,
  });

  final String label;
  final TextEditingController controller;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(label, style: UiText.sans(11.5, color: c.muted)),
        TextStudioInputField(
          controller: controller,
          autofocus: autofocus,
        ),
      ],
    );
  }
}

class _InspectorCard extends StatelessWidget {
  const _InspectorCard({
    super.key,
    required this.title,
    this.trailing,
    required this.child,
  });

  final String title;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(12, weight: FontWeight.w600, color: c.ink),
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 6),
                trailing!,
              ],
            ],
          ),
          child,
        ],
      ),
    );
  }
}

/// 精简原型滑杆（4px 圆槽 + 13px 实心圆钮，贴合原型视觉且无多余 Material 留白）。
class _ParamSlider extends StatelessWidget {
  const _ParamSlider({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final double step;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final ratio = ((value - min) / (max - min)).clamp(0.0, 1.0);

    double snap(double localX, double width) {
      final raw = min + (localX / width).clamp(0.0, 1.0) * (max - min);
      final stepped = ((raw - min) / step).round() * step + min;
      return stepped.clamp(min, max);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          children: [
            Text(label, style: UiText.sans(12, color: c.muted)),
            const Spacer(),
            Text(
              valueLabel,
              style: UiText.mono(12, weight: FontWeight.w600, color: c.ink),
            ),
          ],
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth.clamp(1.0, double.infinity);
            return MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => onChanged(snap(d.localPosition.dx, w)),
                onHorizontalDragUpdate: (d) =>
                    onChanged(snap(d.localPosition.dx, w)),
                child: SizedBox(
                  height: 16,
                  width: w,
                  child: CustomPaint(
                    painter: _MinimalSliderPainter(
                      ratio: ratio,
                      track: c.control,
                      thumb: c.ink,
                      thumbBorder: c.raised,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _MinimalSliderPainter extends CustomPainter {
  const _MinimalSliderPainter({
    required this.ratio,
    required this.track,
    required this.thumb,
    required this.thumbBorder,
  });

  final double ratio;
  final Color track;
  final Color thumb;
  final Color thumbBorder;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, cy - 2, size.width, 4),
        const Radius.circular(99),
      ),
      Paint()..color = track,
    );
    final cx = (6.5 + ratio * (size.width - 13)).clamp(6.5, size.width - 6.5);
    canvas.drawCircle(Offset(cx, cy), 6.5, Paint()..color = thumb);
    canvas.drawCircle(
      Offset(cx, cy),
      6.5,
      Paint()
        ..color = thumbBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _MinimalSliderPainter old) =>
      old.ratio != ratio ||
      old.track != track ||
      old.thumb != thumb ||
      old.thumbBorder != thumbBorder;
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: selected ? c.control : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: selected ? c.border : Colors.transparent),
        ),
        child: Text(
          label,
          style: UiText.sans(
            11,
            weight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? c.ink : c.muted,
          ),
        ),
      ),
    );
  }
}

class _HoverUnderlineTextButton extends StatefulWidget {
  const _HoverUnderlineTextButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  State<_HoverUnderlineTextButton> createState() =>
      _HoverUnderlineTextButtonState();
}

class _HoverUnderlineTextButtonState extends State<_HoverUnderlineTextButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Text(
            widget.label,
            style: UiText.sans(
              11,
              color: _hover ? c.ink : c.muted,
            ).copyWith(
              decoration: _hover ? TextDecoration.underline : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _IconGhostButton extends StatelessWidget {
  const _IconGhostButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: 28,
          height: 28,
          child: Icon(icon, size: 15, color: c.muted),
        ),
      ),
    );
  }
}

class _OutlinedMiniButton extends StatelessWidget {
  const _OutlinedMiniButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: c.raised,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Icon(icon, size: 13.5, color: c.ink),
            Text(
              label,
              style: UiText.sans(12, weight: FontWeight.w500, color: c.ink),
            ),
          ],
        ),
      ),
    );
  }
}

class _GhostMiniButton extends StatefulWidget {
  const _GhostMiniButton({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  State<_GhostMiniButton> createState() => _GhostMiniButtonState();
}

class _GhostMiniButtonState extends State<_GhostMiniButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _hover ? c.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            widget.label,
            style: UiText.sans(
              12,
              weight: FontWeight.w500,
              color: _hover ? c.ink : c.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandMiniButton extends StatefulWidget {
  const _BrandMiniButton({
    super.key,
    this.icon,
    required this.label,
    this.shortcutHint,
    this.height = 30,
    required this.onTap,
  });

  final IconData? icon;
  final String label;
  final String? shortcutHint;
  final double height;
  final VoidCallback onTap;

  @override
  State<_BrandMiniButton> createState() => _BrandMiniButtonState();
}

class _BrandMiniButtonState extends State<_BrandMiniButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final bg = _hover ? Color.lerp(c.brand, Colors.white, .10)! : c.brand;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: widget.height,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              if (widget.icon != null)
                Icon(widget.icon, size: 15, color: c.onBrand),
              Text(
                widget.label,
                style: UiText.sans(
                  12.5,
                  weight: FontWeight.w600,
                  color: c.onBrand,
                ),
              ),
              if (widget.shortcutHint != null)
                Text(
                  widget.shortcutHint!,
                  style: UiText.mono(
                    10.5,
                    color: c.onBrand.withValues(alpha: .76),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TinyAction extends StatefulWidget {
  const _TinyAction({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.accent = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool accent;

  @override
  State<_TinyAction> createState() => _TinyActionState();
}

class _TinyActionState extends State<_TinyAction> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final color = widget.accent ? c.accent : (_hover ? c.ink : c.muted);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: _hover ? c.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 3,
            children: [
              if (widget.icon != null)
                Icon(widget.icon, size: 11.5, color: color),
              Text(
                widget.label,
                style: UiText.sans(
                  11,
                  weight: FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomPresetChip extends StatefulWidget {
  const _CustomPresetChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_CustomPresetChip> createState() => _CustomPresetChipState();
}

class _CustomPresetChipState extends State<_CustomPresetChip> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: widget.selected
                ? c.accent.withValues(alpha: .13)
                : (_hover ? c.hover : c.control),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: widget.selected
                  ? c.accent
                  : (_hover ? c.strong : c.border),
            ),
          ),
          child: Text(
            widget.label,
            style: UiText.sans(
              11,
              weight: widget.selected ? FontWeight.w600 : FontWeight.w500,
              color: widget.selected ? c.accent : (_hover ? c.ink : c.muted),
            ),
          ),
        ),
      ),
    );
  }
}

/// 世界书共享组挂载切换胶囊：采用克制单色明暗与微点表达选中态，避免与下方词条列表抢焦点。
class _SharedGroupToggleChip extends StatefulWidget {
  const _SharedGroupToggleChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeText,
    this.leadingCodexIcon,
    this.onTune,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? badgeText;
  final TextCodexIconKind? leadingCodexIcon;
  final VoidCallback? onTune;

  @override
  State<_SharedGroupToggleChip> createState() => _SharedGroupToggleChipState();
}

class _SharedGroupToggleChipState extends State<_SharedGroupToggleChip> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final edited = widget.badgeText != null && widget.badgeText!.isNotEmpty;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: widget.selected
                ? (c.dark ? const Color(0xFF232328) : c.control)
                : (_hover ? c.hover : c.panel),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: edited
                  ? const Color(0xFFE5A00D).withValues(alpha: 0.45)
                  : (widget.selected
                        ? c.strong
                        : (_hover ? c.strong.withValues(alpha: .7) : c.border)),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              if (widget.leadingCodexIcon != null)
                TextCodexIcon(
                  widget.leadingCodexIcon!,
                  size: 13.5,
                  color: widget.selected ? c.ink : c.faint,
                )
              else if (widget.selected)
                Container(
                  width: 5.5,
                  height: 5.5,
                  decoration: BoxDecoration(
                    color: c.ink.withValues(alpha: .86),
                    shape: BoxShape.circle,
                  ),
                ),
              Text(
                widget.label,
                style: UiText.sans(
                  11,
                  weight: widget.selected ? FontWeight.w500 : FontWeight.w400,
                  color: widget.selected
                      ? c.ink
                      : (_hover ? c.ink : c.muted),
                ),
              ),
              if (edited)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4.5,
                    vertical: 0.5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE5A00D).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    widget.badgeText!,
                    style: UiText.sans(
                      9.5,
                      weight: FontWeight.w600,
                      color: const Color(0xFFF5C76B),
                    ),
                  ),
                ),
              if (widget.onTune != null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onTune,
                  child: Icon(
                    Icons.tune_rounded,
                    size: 12,
                    color: c.muted,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 统一思考条组件：收起态单行横向实时追尾（左侧渐隐），点击平滑展开后支持固定最大高度内部滚轮查阅与智能追底。
///
/// 同时复用于底部悬浮思考条（非保留思维链模式）与正文上方内联 Harness 过程头（保留思维链/工具模式）。
class TextStudioThinkingStrip extends StatefulWidget {
  const TextStudioThinkingStrip({
    super.key,
    required this.thinkingText,
    this.completed = false,
    this.initiallyExpanded = false,
    this.summaryBadge,
  });

  final String thinkingText;
  final bool completed;
  final bool initiallyExpanded;
  final String? summaryBadge;

  @override
  State<TextStudioThinkingStrip> createState() =>
      _TextStudioThinkingStripState();
}

class _TextStudioThinkingStripState extends State<TextStudioThinkingStrip> {
  final _hScroll = ScrollController();
  final _vScroll = ScrollController();
  late bool _expanded = widget.initiallyExpanded;
  bool _hover = false;
  bool _hOverflow = false;
  late bool _stickToBottom = !widget.completed;
  bool _programmaticScroll = false;

  @override
  void initState() {
    super.initState();
    _vScroll.addListener(_onVerticalScroll);
    _scheduleScrollSync(jumpVertical: _expanded && !widget.completed);
  }

  @override
  void didUpdateWidget(covariant TextStudioThinkingStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.thinkingText != widget.thinkingText) {
      _scheduleScrollSync(
        jumpVertical: _expanded && !widget.completed && _stickToBottom,
      );
    }
  }

  @override
  void dispose() {
    _vScroll.removeListener(_onVerticalScroll);
    _hScroll.dispose();
    _vScroll.dispose();
    super.dispose();
  }

  void _onVerticalScroll() {
    if (_programmaticScroll || !_vScroll.hasClients) return;
    final pos = _vScroll.position;
    final atBottom = (pos.maxScrollExtent - pos.pixels) <= 24.0;
    if (atBottom != _stickToBottom) {
      _stickToBottom = atBottom;
    }
  }

  void _scheduleScrollSync({required bool jumpVertical}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_expanded && _hScroll.hasClients) {
        final max = _hScroll.position.maxScrollExtent;
        final overflow = max > 1.0;
        if (overflow != _hOverflow) {
          setState(() => _hOverflow = overflow);
        }
        if (overflow && (_hScroll.offset - max).abs() > 0.5) {
          _hScroll.jumpTo(max);
        }
      }
      if (jumpVertical && _expanded && _vScroll.hasClients) {
        final max = _vScroll.position.maxScrollExtent;
        if ((_vScroll.offset - max).abs() > 0.5) {
          _programmaticScroll = true;
          try {
            _vScroll.jumpTo(max);
          } finally {
            _programmaticScroll = false;
          }
        }
      }
    });
  }

  void _toggleExpanded() {
    setState(() {
      _expanded = !_expanded;
      if (_expanded) {
        _stickToBottom = !widget.completed;
      }
    });
    _scheduleScrollSync(jumpVertical: _expanded && !widget.completed);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final singleLine = widget.thinkingText
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final fullText = widget.thinkingText.trim();
    final maxPanelHeight = math.min(
      240.0,
      math.max(120.0, MediaQuery.sizeOf(context).height * 0.35),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: _expanded || _hover ? c.strong.withValues(alpha: .55) : c.border,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _hover = true),
              onExit: (_) => setState(() => _hover = false),
              child: GestureDetector(
                key: const Key('text-studio-thinking-toggle'),
                behavior: HitTestBehavior.opaque,
                onTap: _toggleExpanded,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    spacing: 8,
                    children: [
                      if (!widget.completed)
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.6,
                            color: c.accent,
                          ),
                        )
                      else
                        Icon(
                          Icons.check_circle_outline_rounded,
                          size: 13.5,
                          color: c.ok,
                        ),
                      Text(
                        widget.completed
                            ? l.textStudio_thinkingDone
                            : l.textStudio_thinkingStatus,
                        style: UiText.sans(
                          11,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                      if (widget.summaryBadge case final badge?
                          when badge.trim().isNotEmpty)
                        Text(
                          '· $badge',
                          style: UiText.sans(11, color: c.muted),
                        ),
                      Expanded(
                        child: _expanded
                            ? const SizedBox.shrink()
                            : ShaderMask(
                                blendMode: BlendMode.dstIn,
                                shaderCallback: (bounds) {
                                  if (!_hOverflow || bounds.width <= 0) {
                                    return const LinearGradient(
                                      colors: [Colors.black, Colors.black],
                                    ).createShader(bounds);
                                  }
                                  final fadeStop = (26.0 / bounds.width).clamp(
                                    0.05,
                                    0.35,
                                  );
                                  return LinearGradient(
                                    colors: const [
                                      Colors.transparent,
                                      Colors.black,
                                      Colors.black,
                                    ],
                                    stops: [0.0, fadeStop, 1.0],
                                  ).createShader(bounds);
                                },
                                child: SingleChildScrollView(
                                  key: const Key(
                                    'text-studio-thinking-ticker-scroll',
                                  ),
                                  controller: _hScroll,
                                  scrollDirection: Axis.horizontal,
                                  physics: const NeverScrollableScrollPhysics(),
                                  child: Text(
                                    singleLine,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: UiText.sans(11, color: c.faint),
                                  ),
                                ),
                              ),
                      ),
                      Icon(
                        _expanded
                            ? Icons.keyboard_arrow_down_rounded
                            : Icons.keyboard_arrow_up_rounded,
                        size: 15,
                        color: _hover ? c.ink : c.faint,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _expanded
                  ? Container(
                      key: const Key('text-studio-thinking-expanded-body'),
                      decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: c.border)),
                        color: c.bg.withValues(alpha: c.dark ? .45 : .55),
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: maxPanelHeight),
                        child: Scrollbar(
                          controller: _vScroll,
                          thumbVisibility: true,
                          child: Listener(
                            onPointerSignal: (event) {
                              if (event is PointerScrollEvent &&
                                  event.scrollDelta.dy < 0) {
                                _stickToBottom = false;
                              }
                            },
                            child: SingleChildScrollView(
                              key: const Key('text-studio-thinking-body-scroll'),
                              controller: _vScroll,
                              padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
                              child: SelectionArea(
                                child: SizedBox(
                                  width: double.infinity,
                                  child: Text(
                                    fullText,
                                    style: UiText.sans(
                                      11.5,
                                      color: c.muted,
                                      height: 1.6,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

String _fmtTok(int tokens) => formatTextStudioTokens(tokens);

/// 流式生成光标：未出字等待态按标准编辑器节奏（~530ms）自然闪烁并贴齐行首，
/// 持续吐字时常亮跟随字尾；系统关闭动画时优雅定格不启动循环 Ticker。
class _StreamingCaret extends StatefulWidget {
  const _StreamingCaret({
    super.key,
    required this.color,
    required this.fontSize,
    required this.blinking,
    this.leadingGap = 0,
  });

  final Color color;
  final double fontSize;
  final bool blinking;
  final double leadingGap;

  @override
  State<_StreamingCaret> createState() => _StreamingCaretState();
}

class _StreamingCaretState extends State<_StreamingCaret>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;
  bool _still = false;

  void _sync() {
    final shouldBlink = widget.blinking && !_still;
    if (shouldBlink) {
      _ctrl ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1060),
      );
      if (!_ctrl!.isAnimating) {
        _ctrl!.repeat();
      }
    } else {
      _ctrl?.stop();
      _ctrl?.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(covariant _StreamingCaret oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.blinking != widget.blinking) {
      _sync();
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bar = Padding(
      padding: EdgeInsets.only(left: widget.leadingGap),
      child: Container(
        width: 2.0,
        height: (widget.fontSize * 1.12).clamp(14.0, 26.0),
        decoration: BoxDecoration(
          color: widget.color,
          borderRadius: BorderRadius.circular(1.0),
        ),
      ),
    );
    final ctrl = _ctrl;
    if (!widget.blinking || _still || ctrl == null) {
      return bar;
    }
    return AnimatedBuilder(
      animation: ctrl,
      builder: (_, child) => Opacity(
        opacity: ctrl.value < 0.5 ? 1.0 : 0.0,
        child: child,
      ),
      child: bar,
    );
  }
}

String _formatRelativeTime(DateTime updatedAt) {
  final diff = DateTime.now().difference(updatedAt);
  if (diff.inMinutes < 2) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m';
  if (diff.inHours < 24) return '${diff.inHours}h';
  if (diff.inDays < 30) return '${diff.inDays}d';
  return '${updatedAt.month}/${updatedAt.day}';
}

/// 第三方引擎右侧「面板」顶部单活微场景（`scene`）沙盒画布视窗：
/// - 多个 `scene` 卡共用唯一 1 个活跃 WebView2 宿主 + 紧凑标签切换；
/// - 弹出至方案 B 独立放大窗时自动收成轻量占位收回条，确保全局单活；
/// - 顶栏提供手绘 `SceneForgeIcon`「工匠」按钮，点击直接复用右侧文本 Agent 侧栏进入该卡一对一精修。
class _StorySceneDockedStage extends StatelessWidget {
  const _StorySceneDockedStage({
    super.key,
    required this.scenes,
    required this.activeScene,
    required this.generating,
    required this.poppedOut,
    required this.paused,
    required this.hiddenForModal,
    required this.viewportBuilder,
    required this.onSelectScene,
    this.onReorderScenes,
    required this.onTogglePopout,
    required this.onTogglePause,
    required this.onToggleCollapse,
    required this.onTogglePin,
    required this.onRollback,
    required this.onDelete,
    required this.onSetState,
    required this.onSendAction,
    required this.onFillInput,
  });

  final List<TextStoryBoardCard> scenes;
  final TextStoryBoardCard activeScene;
  final bool generating;
  final bool poppedOut;
  final bool paused;
  final bool hiddenForModal;
  final TextSceneViewportBuilder? viewportBuilder;
  final ValueChanged<String> onSelectScene;
  final ValueChanged<List<String>>? onReorderScenes;
  final ValueChanged<bool> onTogglePopout;
  final VoidCallback onTogglePause;
  final VoidCallback onToggleCollapse;
  final VoidCallback onTogglePin;
  final VoidCallback? onRollback;
  final VoidCallback onDelete;
  final void Function(Map<String, dynamic> patch) onSetState;
  final void Function(String text, TextComposerMode mode) onSendAction;
  final void Function(String text, TextComposerMode mode) onFillInput;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return Container(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
            decoration: BoxDecoration(
              color: c.raised,
              border: Border(bottom: BorderSide(color: c.border)),
            ),
            child: Row(
              spacing: 4,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 4,
                      children: [
                        for (final sc in scenes)
                          Builder(
                            builder: (_) {
                              final tabChip = MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: GestureDetector(
                                  onTap: () => onSelectScene(sc.id),
                                  child: Container(
                                    key: Key('text-studio-scene-tab-${sc.id}'),
                                    child: TextBoardCardTitleBadge(
                                      card: sc,
                                      active: sc.id == activeScene.id,
                                      isTab: scenes.length > 1,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ),
                              );
                              if (onReorderScenes == null) return tabChip;
                              return DragTarget<String>(
                                onWillAcceptWithDetails: (details) =>
                                    details.data != sc.id,
                                onAcceptWithDetails: (details) {
                                  final ids = scenes.map((s) => s.id).toList();
                                  final from = ids.indexOf(details.data);
                                  final to = ids.indexOf(sc.id);
                                  if (from < 0 || to < 0 || from == to) return;
                                  final moved = ids.removeAt(from);
                                  ids.insert(to, moved);
                                  onReorderScenes!(ids);
                                },
                                builder: (context, candidate, _) =>
                                    Draggable<String>(
                                      data: sc.id,
                                      feedback: Material(
                                        color: Colors.transparent,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: c.raised,
                                            borderRadius: BorderRadius.circular(
                                              5,
                                            ),
                                            border: Border.all(color: c.accent),
                                          ),
                                          child: Text(
                                            sc.title,
                                            style: UiText.sans(
                                              11,
                                              weight: FontWeight.w600,
                                              color: c.ink,
                                            ),
                                          ),
                                        ),
                                      ),
                                      childWhenDragging: Opacity(
                                        opacity: 0.4,
                                        child: tabChip,
                                      ),
                                      child: Container(
                                        decoration: candidate.isNotEmpty
                                            ? BoxDecoration(
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                                border: Border.all(
                                                  color: c.accent,
                                                ),
                                              )
                                            : null,
                                        child: tabChip,
                                      ),
                                    ),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),
                if (onRollback != null)
                  Tooltip(
                    message: l.textStudio_sceneRollbackTooltip,
                    child: InkWell(
                      key: Key('text-studio-scene-rollback-${activeScene.id}'),
                      onTap: onRollback,
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(Icons.undo_rounded, size: 13.5, color: c.muted),
                      ),
                    ),
                  ),
                Tooltip(
                  message: poppedOut
                      ? l.textStudio_sceneDockBack
                      : l.textStudio_scenePopout,
                  child: InkWell(
                    key: Key('text-studio-scene-popout-${activeScene.id}'),
                    onTap: () => onTogglePopout(!poppedOut),
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        poppedOut
                            ? Icons.close_fullscreen_rounded
                            : Icons.open_in_full_rounded,
                        size: 13,
                        color: c.accent,
                      ),
                    ),
                  ),
                ),
                Tooltip(
                  message: paused
                      ? l.textStudio_sceneResume
                      : l.textStudio_scenePause,
                  child: InkWell(
                    key: Key('text-studio-scene-pause-${activeScene.id}'),
                    onTap: onTogglePause,
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                        size: 13.5,
                        color: c.muted,
                      ),
                    ),
                  ),
                ),
                Tooltip(
                  message: l.textStudio_boardPinContext,
                  child: InkWell(
                    onTap: onTogglePin,
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        activeScene.pinToContext
                            ? Icons.link_rounded
                            : Icons.link_off_rounded,
                        size: 14,
                        color: activeScene.pinToContext ? c.ink : c.faint,
                      ),
                    ),
                  ),
                ),
                InkWell(
                  onTap: onToggleCollapse,
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      activeScene.collapsed
                          ? Icons.keyboard_arrow_right
                          : Icons.keyboard_arrow_down,
                      size: 14,
                      color: c.muted,
                    ),
                  ),
                ),
                InkWell(
                  key: Key('text-studio-board-delete-${activeScene.id}'),
                  onTap: onDelete,
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(Icons.close, size: 13, color: c.faint),
                  ),
                ),
              ],
            ),
          ),
          if (poppedOut)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l.textStudio_sceneRunningInPopout,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(11, color: c.muted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    key: const Key('text-studio-scene-dock-back-banner'),
                    onTap: () => onTogglePopout(false),
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: c.accent.withValues(alpha: .16),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        l.textStudio_sceneDockBack,
                        style: UiText.sans(
                          11,
                          weight: FontWeight.w600,
                          color: c.accent,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (!activeScene.collapsed)
            SizedBox(
              height: 224,
              child: viewportBuilder != null
                  ? viewportBuilder!(
                      context,
                      card: activeScene,
                      generating: generating,
                      paused: paused,
                      hiddenForModal: hiddenForModal,
                      onSetState: onSetState,
                      onSendAction: onSendAction,
                      onFillInput: onFillInput,
                    )
                  : _SceneFallbackPreview(card: activeScene),
            ),
        ],
      ),
    );
  }
}

class _SceneFallbackPreview extends StatelessWidget {
  const _SceneFallbackPreview({required this.card});

  final TextStoryBoardCard card;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      color: c.bg,
      padding: const EdgeInsets.all(12),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          TextPixelIcon(
            iconKey: card.icon.isNotEmpty ? card.icon : 'layers',
            size: 20,
            color: card.tone.isNotEmpty
                ? resolveNarrativeToneColor(c, card.tone)
                : c.muted,
          ),
          Text(
            card.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiText.sans(12, weight: FontWeight.w600, color: c.ink),
          ),
          if (card.summary.trim().isNotEmpty)
            Text(
              card.summary.trim(),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: UiText.sans(11, color: c.muted, height: 1.45),
            ),
        ],
      ),
    );
  }
}

/// 卡片自定义标题徽章（#1）：统一支持 204 像素图标、任意主色、可选细框与柔和填充；
/// 未配置样式时保持纯中性简洁文字，彻底取消写死的蓝底蓝字胶囊。
class TextBoardCardTitleBadge extends StatelessWidget {
  const TextBoardCardTitleBadge({
    super.key,
    required this.card,
    this.active = true,
    this.isTab = false,
    this.fontSize = 12,
    this.fallbackTitle,
  });

  final TextStoryBoardCard card;
  final bool active;
  final bool isTab;
  final double fontSize;
  final String? fallbackTitle;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final hasTone = card.tone.trim().isNotEmpty;
    final resolvedTone = hasTone ? resolveStageColor(c, card.tone) : c.ink;
    final hasChrome = card.titleBorder || card.titleFill;
    final showNeutralTab = isTab && !hasChrome && active;
    final fg = active
        ? resolvedTone
        : (hasTone ? resolvedTone.withValues(alpha: .72) : c.muted);
    final label = card.title.isEmpty ? (fallbackTitle ?? '') : card.title;

    final inner = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        if (card.icon.trim().isNotEmpty)
          TextPixelIcon(
            iconKey: card.icon.trim(),
            size: fontSize + 1.5,
            color: fg,
          ),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiText.sans(
              fontSize,
              weight: active ? FontWeight.w600 : FontWeight.w500,
              color: fg,
            ),
          ),
        ),
      ],
    );

    if (!hasChrome && !showNeutralTab) {
      return Padding(
        padding: EdgeInsets.symmetric(
          horizontal: isTab ? 6 : 0,
          vertical: isTab ? 2.5 : 0,
        ),
        child: inner,
      );
    }

    final borderColor = hasChrome && card.titleBorder
        ? (hasTone ? resolvedTone : c.strong).withValues(
            alpha: active ? (c.dark ? .52 : .44) : .26,
          )
        : (showNeutralTab ? c.strong : Colors.transparent);
    final fillColor = hasChrome && card.titleFill
        ? (hasTone ? resolvedTone : c.ink).withValues(
            alpha: active ? (c.dark ? .15 : .10) : .05,
          )
        : (showNeutralTab ? c.control : Colors.transparent);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: 7,
        vertical: isTab ? 2.5 : 2,
      ),
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: borderColor),
      ),
      child: inner,
    );
  }
}

/// 第三方引擎右侧「面板」自定义卡片渲染组件（支持 text / tags / kv / list / meters / svg）。
class _StoryBoardCardTile extends StatelessWidget {
  const _StoryBoardCardTile({
    super.key,
    required this.card,
    this.dragIndex,
    required this.onToggleCollapse,
    required this.onTogglePin,
    required this.onEdit,
    required this.onDelete,
    required this.onToggleListItem,
    this.onZoomSvg,
  });

  final TextStoryBoardCard card;
  final int? dragIndex;
  final VoidCallback onToggleCollapse;
  final VoidCallback onTogglePin;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<int> onToggleListItem;
  final VoidCallback? onZoomSvg;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: card.pinToContext ? c.border : c.border.withValues(alpha: .65),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 7,
        children: [
          Row(
            children: [
              if (dragIndex != null)
                Tooltip(
                  message: l.textStudio_dragReorderTooltip,
                  child: ReorderableDragStartListener(
                    index: dragIndex!,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: Padding(
                        key: Key('text-studio-board-drag-${card.id}'),
                        padding: const EdgeInsets.only(right: 3),
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          size: 13.5,
                          color: c.faint,
                        ),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onToggleCollapse,
                    child: Row(
                      children: [
                        Icon(
                          card.collapsed
                              ? Icons.keyboard_arrow_right
                              : Icons.keyboard_arrow_down,
                          size: 14,
                          color: c.muted,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: TextBoardCardTitleBadge(
                            card: card,
                            active: true,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Tooltip(
                message: l.textStudio_boardPinContext,
                child: InkWell(
                  key: Key('text-studio-board-pin-${card.id}'),
                  onTap: onTogglePin,
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      card.pinToContext
                          ? Icons.link_rounded
                          : Icons.link_off_rounded,
                      size: 14,
                      color: card.pinToContext ? c.ink : c.faint,
                    ),
                  ),
                ),
              ),
              InkWell(
                key: Key('text-studio-board-edit-${card.id}'),
                onTap: onEdit,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(Icons.edit_outlined, size: 13, color: c.muted),
                ),
              ),
              InkWell(
                key: Key('text-studio-board-delete-${card.id}'),
                onTap: onDelete,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(Icons.close, size: 13, color: c.faint),
                ),
              ),
            ],
          ),
          if (!card.collapsed) _buildBody(context, c),
        ],
      ),
    );
  }

  Color _meterToneColor(UiColors c, String tone) => switch (tone.toLowerCase()) {
    'ok' || 'green' || 'emerald' => c.ok,
    'warn' || 'amber' || 'yellow' => c.warn,
    'err' || 'error' || 'red' || 'danger' => c.error,
    'muted' || 'gray' => c.muted,
    _ => c.accent,
  };

  Widget _buildBody(BuildContext context, UiColors c) {
    switch (card.kind) {
      case TextStoryBoardCardKind.text:
        if (card.text.trim().isEmpty) {
          return Text('—', style: UiText.sans(11.5, color: c.faint));
        }
        return TextStudioMarkdown(
          data: card.text,
          fontSize: 11.5,
          lineHeight: 1.55,
          textColor: c.muted,
        );
      case TextStoryBoardCardKind.tags:
        if (card.items.isEmpty) {
          return Text('—', style: UiText.sans(11.5, color: c.faint));
        }
        return Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final tag in card.items)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                decoration: BoxDecoration(
                  color: c.control,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: c.border),
                ),
                child: Text(tag, style: UiText.sans(11, color: c.ink)),
              ),
          ],
        );
      case TextStoryBoardCardKind.kv:
        if (card.entries.isEmpty) {
          return Text('—', style: UiText.sans(11.5, color: c.faint));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            for (final entry in card.entries.entries)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 84,
                    child: Text(
                      entry.key,
                      style: UiText.sans(11, color: c.faint),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      entry.value,
                      style: UiText.mono(11, color: c.ink, height: 1.4),
                    ),
                  ),
                ],
              ),
          ],
        );
      case TextStoryBoardCardKind.list:
        if (card.items.isEmpty) {
          return Text('—', style: UiText.sans(11.5, color: c.faint));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            for (var i = 0; i < card.items.length; i++)
              Builder(
                builder: (_) {
                  final done = i < card.checked.length && card.checked[i];
                  return MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onToggleListItem(i),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 1.5),
                            child: Icon(
                              done
                                  ? Icons.check_box_rounded
                                  : Icons.check_box_outline_blank_rounded,
                              size: 14,
                              color: done ? c.ok : c.muted,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              card.items[i],
                              style: UiText.sans(
                                11.5,
                                color: done ? c.faint : c.ink,
                                height: 1.4,
                              ).copyWith(
                                decoration: done
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        );
      case TextStoryBoardCardKind.meters:
        if (card.meters.isEmpty) {
          return Text('—', style: UiText.sans(11.5, color: c.faint));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            for (final m in card.meters)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          m.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(11, color: c.muted),
                        ),
                      ),
                      Text(
                        m.formattedReadout,
                        style: UiText.mono(
                          11,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                    ],
                  ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      height: 6,
                      color: c.control,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: m.ratio.clamp(0.03, 1.0),
                          child: ColoredBox(color: _meterToneColor(c, m.tone)),
                        ),
                      ),
                    ),
                  ),
                  if (m.note.isNotEmpty)
                    Text(
                      m.note,
                      style: UiText.sans(10.5, color: c.faint),
                    ),
                ],
              ),
          ],
        );
      case TextStoryBoardCardKind.svg:
        final sanitized = SceneHtmlSanitizer.sanitizeBoardSvg(
          card.svg,
          themeVars: buildStudioThemeCssVars(c),
        );
        if (sanitized == null) {
          return Text(
            card.summary.isNotEmpty ? card.summary : '—',
            style: UiText.sans(11.5, color: c.faint),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            MouseRegion(
              cursor: onZoomSvg != null
                  ? SystemMouseCursors.click
                  : MouseCursor.defer,
              child: GestureDetector(
                onTap: onZoomSvg,
                child: Container(
                  key: Key('text-studio-board-svg-${card.id}'),
                  constraints: const BoxConstraints(maxHeight: 160),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: c.bg,
                    borderRadius: BorderRadius.circular(7),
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
            ),
            if (card.summary.trim().isNotEmpty)
              Text(
                card.summary.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(10.5, color: c.faint, height: 1.4),
              ),
          ],
        );
      case TextStoryBoardCardKind.scene:
        return _SceneFallbackPreview(card: card);
    }
  }
}

/// 面板工匠子代理沟通中的专属动态图标（柔和紫系呼吸光晕 + 微律动；减弱动效下静稳展示）。
class _AnimatedBoardAgentIcon extends StatefulWidget {
  const _AnimatedBoardAgentIcon({required this.running, required this.color});

  final bool running;
  final Color color;

  @override
  State<_AnimatedBoardAgentIcon> createState() =>
      _AnimatedBoardAgentIconState();
}

class _AnimatedBoardAgentIconState extends State<_AnimatedBoardAgentIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.running) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant _AnimatedBoardAgentIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.running && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!widget.running && _ctrl.isAnimating) {
      _ctrl
        ..stop()
        ..reset();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (!widget.running) {
      return SceneForgeIcon(size: 13, color: widget.color);
    }
    if (reduced) {
      return Container(
        key: const Key('text-studio-board-agent-animated-icon'),
        width: 16,
        height: 16,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: widget.color.withValues(alpha: .16),
          shape: BoxShape.circle,
        ),
        child: SceneForgeIcon(size: 12.5, color: widget.color),
      );
    }
    return AnimatedBuilder(
      key: const Key('text-studio-board-agent-animated-icon'),
      animation: _ctrl,
      builder: (context, _) {
        final t = _ctrl.value;
        final pulse = 0.5 + 0.5 * math.sin(t * math.pi * 2);
        return SizedBox(
          width: 18,
          height: 18,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Transform.rotate(
                angle: t * math.pi * 2,
                child: CustomPaint(
                  size: const Size.square(18),
                  painter: _ForgeOrbitPainter(
                    color: widget.color.withValues(alpha: 0.45 + 0.45 * pulse),
                  ),
                ),
              ),
              Transform.scale(
                scale: 0.94 + 0.08 * pulse,
                child: SceneForgeIcon(
                  size: 11.5,
                  color: widget.color.withValues(alpha: 0.8 + 0.2 * pulse),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ForgeOrbitPainter extends CustomPainter {
  const _ForgeOrbitPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(rect.deflate(1.0), -math.pi / 2, math.pi * 0.85, false, paint);
    canvas.drawArc(
      rect.deflate(1.0),
      math.pi / 2,
      math.pi * 0.45,
      false,
      paint..color = color.withValues(alpha: color.a * 0.45),
    );
  }

  @override
  bool shouldRepaint(covariant _ForgeOrbitPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// 第三方 Pi 引擎正文块上方工具调用过程条（8.2：工匠动效图标、按内容自适应铺满宽、全程可点击展开看收发详情）。
class _StoryToolStepsBar extends StatefulWidget {
  const _StoryToolStepsBar({super.key, required this.steps});

  final List<TextStoryToolStep> steps;

  @override
  State<_StoryToolStepsBar> createState() => _StoryToolStepsBarState();
}

class _StoryToolStepsBarState extends State<_StoryToolStepsBar> {
  String? _expandedId;

  IconData _toolIcon(String name) => switch (name) {
    'board_agent' || 'story_board' => Icons.dashboard_customize_outlined,
    'lorebook_manage' => Icons.menu_book_outlined,
    'bash' => Icons.terminal_rounded,
    'read' || 'write' || 'edit' => Icons.description_outlined,
    _ => Icons.build_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxPillWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 700.0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 5,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 5,
              children: [
                for (final step in widget.steps)
                  Builder(
                    builder: (_) {
                      final isBoardAgent = step.name == 'board_agent';
                      final isRunning = step.status == 'running';
                      final isExpanded = _expandedId == step.id;
                      final maintColor = maintenanceAccentColor(c);
                      final accentBorder = isExpanded
                          ? (isBoardAgent
                                ? maintColor.withValues(alpha: .52)
                                : c.strong)
                          : (isBoardAgent && isRunning
                                ? maintColor.withValues(alpha: .34)
                                : c.border);
                      final pillBg = isBoardAgent
                          ? (isExpanded || isRunning
                                ? maintColor.withValues(
                                    alpha: c.dark ? .11 : .08,
                                  )
                                : c.raised)
                          : c.raised;
                      return MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          key: Key('text-studio-tool-pill-${step.id}'),
                          onTap: () => setState(
                            () => _expandedId = isExpanded ? null : step.id,
                          ),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: maxPillWidth),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 140),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4.5,
                              ),
                              decoration: BoxDecoration(
                                color: pillBg,
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(color: accentBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 6,
                                children: [
                                  if (isBoardAgent) ...[
                                    if (!isRunning)
                                      Icon(
                                        step.status == 'failed'
                                            ? Icons.error_outline_rounded
                                            : Icons.check_rounded,
                                        size: 12,
                                        color: step.status == 'failed'
                                            ? c.error
                                            : c.ok,
                                      ),
                                    _AnimatedBoardAgentIcon(
                                      running: isRunning,
                                      color: step.status == 'failed'
                                          ? c.error
                                          : maintColor,
                                    ),
                                  ] else ...[
                                    if (isRunning)
                                      SizedBox(
                                        width: 11,
                                        height: 11,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 1.5,
                                          color: c.accent,
                                        ),
                                      )
                                    else
                                      Icon(
                                        step.status == 'failed'
                                            ? Icons.error_outline_rounded
                                            : Icons.check_rounded,
                                        size: 12,
                                        color: step.status == 'failed'
                                            ? c.error
                                            : c.ok,
                                      ),
                                    Icon(
                                      _toolIcon(step.name),
                                      size: 12,
                                      color: c.muted,
                                    ),
                                  ],
                                  Text(
                                    step.name,
                                    style: UiText.mono(
                                      10.5,
                                      weight: FontWeight.w600,
                                      color: isBoardAgent
                                          ? maintenanceTextColor(c)
                                          : c.ink,
                                    ),
                                  ),
                                  if (step.summary.isNotEmpty)
                                    Flexible(
                                      child: Text(
                                        step.summary,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: UiText.sans(
                                          11,
                                          color: isExpanded ? c.ink : c.muted,
                                        ),
                                      ),
                                    ),
                                  Icon(
                                    isExpanded
                                        ? Icons.keyboard_arrow_up_rounded
                                        : Icons.keyboard_arrow_down_rounded,
                                    size: 14,
                                    color: c.faint,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
            if (_expandedId != null)
              Builder(
                builder: (_) {
                  final step = widget.steps
                      .where((s) => s.id == _expandedId)
                      .firstOrNull;
                  if (step == null) return const SizedBox.shrink();
                  final isBoardAgent = step.name == 'board_agent';
                  final maintColor = maintenanceAccentColor(c);
                  final sentText = step.inputDetail.trim().isNotEmpty
                      ? step.inputDetail.trim()
                      : step.summary.trim();
                  final resultText = step.resultSummary.trim();
                  final isRunning = step.status == 'running';
                  return Container(
                    key: Key('text-studio-tool-detail-${step.id}'),
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 260),
                    padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
                    decoration: BoxDecoration(
                      color: c.bg.withValues(alpha: c.dark ? .68 : .82),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isBoardAgent
                            ? maintColor.withValues(alpha: .28)
                            : c.border,
                      ),
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        spacing: 8,
                        children: [
                          if (sentText.isNotEmpty) ...[
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 4,
                              children: [
                                Text(
                                  isBoardAgent
                                      ? l.textStudio_boardAgentSentLabel
                                      : l.textStudio_toolInputLabel,
                                  style: UiText.sans(
                                    10.5,
                                    weight: FontWeight.w600,
                                    color: isBoardAgent ? maintColor : c.faint,
                                  ),
                                ),
                                if (isBoardAgent)
                                  TextStudioMarkdown(
                                    data: sentText,
                                    fontSize: 12,
                                    lineHeight: 1.55,
                                    textColor: c.ink,
                                  )
                                else
                                  SelectableText(
                                    sentText,
                                    style: UiText.mono(
                                      10.5,
                                      color: c.ink,
                                      height: 1.45,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                          if (isRunning)
                            Row(
                              spacing: 6,
                              children: [
                                if (isBoardAgent)
                                  _AnimatedBoardAgentIcon(
                                    running: true,
                                    color: maintColor,
                                  )
                                else
                                  SizedBox(
                                    width: 11,
                                    height: 11,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.5,
                                      color: c.accent,
                                    ),
                                  ),
                                Text(
                                  l.textStudio_boardAgentWorking,
                                  style: UiText.sans(11, color: c.muted),
                                ),
                              ],
                            )
                          else if (resultText.isNotEmpty) ...[
                            if (sentText.isNotEmpty)
                              Divider(height: 1, color: c.border),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 4,
                              children: [
                                Text(
                                  isBoardAgent
                                      ? l.textStudio_boardAgentReplyLabel
                                      : l.textStudio_toolResultLabel,
                                  style: UiText.sans(
                                    10.5,
                                    weight: FontWeight.w600,
                                    color: step.status == 'failed'
                                        ? c.error
                                        : c.ok,
                                  ),
                                ),
                                if (isBoardAgent)
                                  TextStudioMarkdown(
                                    data: resultText,
                                    fontSize: 12,
                                    lineHeight: 1.55,
                                    textColor: c.muted,
                                  )
                                else
                                  SelectableText(
                                    resultText,
                                    style: UiText.mono(
                                      10.5,
                                      color: c.muted,
                                      height: 1.45,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}

/// 第三方引擎「立即压缩会话」按钮。
class _CompactNowButton extends StatefulWidget {
  const _CompactNowButton({
    super.key,
    required this.compacting,
    required this.enabled,
    required this.onTap,
  });

  final bool compacting;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_CompactNowButton> createState() => _CompactNowButtonState();
}

class _CompactNowButtonState extends State<_CompactNowButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return MouseRegion(
      cursor: widget.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.enabled ? widget.onTap : null,
        child: Container(
          height: 30,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: widget.enabled && _hover ? c.hover : c.control,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: widget.enabled && _hover ? c.strong : c.border,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 6,
            children: [
              if (widget.compacting)
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: c.accent,
                  ),
                )
              else
                Icon(
                  Icons.compress_rounded,
                  size: 13.5,
                  color: widget.enabled ? c.ink : c.faint,
                ),
              Text(
                widget.compacting
                    ? l.textStudio_compacting
                    : l.textStudio_compactNow,
                style: UiText.sans(
                  11.5,
                  weight: FontWeight.w500,
                  color: widget.enabled ? c.ink : c.faint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BoardCardEditDialog extends StatefulWidget {
  const _BoardCardEditDialog({this.editing});

  final TextStoryBoardCard? editing;

  @override
  State<_BoardCardEditDialog> createState() => _BoardCardEditDialogState();
}

class _BoardCardEditDialogState extends State<_BoardCardEditDialog> {
  static const _quickIcons = [
    '',
    'scroll',
    'heart',
    'tower',
    'key',
    'eye',
    'skull',
    'lantern',
    'sword',
    'shield',
    'compass',
    'pouch',
    'book',
    'bolt',
    'flame',
    'radio',
  ];
  static const _quickTones = [
    '',
    '#D4B475',
    '#E5484D',
    '#3B82F6',
    '#3DD68C',
    '#9E8CFC',
    '#F59E0B',
  ];

  late TextStoryBoardCardKind _kind =
      widget.editing?.kind ?? TextStoryBoardCardKind.text;
  late bool _pinned = widget.editing?.pinToContext ?? true;
  late String _icon = widget.editing?.icon ?? '';
  late String _tone = widget.editing?.tone ?? '';
  late bool _titleBorder = widget.editing?.titleBorder ?? false;
  late bool _titleFill = widget.editing?.titleFill ?? false;
  late final TextEditingController _titleCtrl = TextEditingController(
    text: widget.editing?.title ?? '',
  );
  late final TextEditingController _bodyCtrl = TextEditingController(
    text: widget.editing == null
        ? ''
        : switch (widget.editing!.kind) {
            TextStoryBoardCardKind.text => widget.editing!.text,
            TextStoryBoardCardKind.tags => widget.editing!.items.join(', '),
            TextStoryBoardCardKind.kv => widget.editing!.entries.entries
                .map((e) => '${e.key}: ${e.value}')
                .join('\n'),
            TextStoryBoardCardKind.list => widget.editing!.items.join('\n'),
            TextStoryBoardCardKind.meters => widget.editing!.meters
                .map(
                  (m) =>
                      '${m.label}: ${m.value}/${m.max}${m.unit.isNotEmpty ? " ${m.unit}" : ""}${m.tone != "accent" ? " | ${m.tone}" : ""}',
                )
                .join('\n'),
            TextStoryBoardCardKind.svg => widget.editing!.svg,
            TextStoryBoardCardKind.scene => widget.editing!.summary,
          },
  );

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      Navigator.pop(context);
      return;
    }
    final editing = widget.editing;
    final rawBody = _bodyCtrl.text;
    final id =
        editing?.id ??
        'card_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

    var text = '';
    var items = const <String>[];
    var entries = const <String, String>{};
    var checked = const <bool>[];
    var meters = const <TextStoryBoardMeter>[];
    var svg = '';
    var summary = editing?.summary ?? '';

    switch (_kind) {
      case TextStoryBoardCardKind.text:
        text = rawBody.trim();
      case TextStoryBoardCardKind.tags:
        items = List.unmodifiable(
          rawBody
              .split(RegExp(r'[,，\r\n]+'))
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty),
        );
      case TextStoryBoardCardKind.kv:
        final map = <String, String>{};
        for (final line in rawBody.split(RegExp(r'\r?\n'))) {
          final trimmed = line.trim();
          if (trimmed.isEmpty) continue;
          final sep = trimmed.indexOf(':');
          final cnSep = trimmed.indexOf('：');
          final idx = (sep >= 0 && (cnSep < 0 || sep < cnSep)) ? sep : cnSep;
          if (idx > 0) {
            map[trimmed.substring(0, idx).trim()] =
                trimmed.substring(idx + 1).trim();
          } else {
            map[trimmed] = '';
          }
        }
        entries = Map.unmodifiable(map);
      case TextStoryBoardCardKind.list:
        final lines = rawBody
            .split(RegExp(r'\r?\n'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        items = List.unmodifiable(lines);
        final prevChecked = editing?.kind == TextStoryBoardCardKind.list
            ? editing!.checked
            : const <bool>[];
        checked = List.unmodifiable([
          for (var i = 0; i < lines.length; i++)
            i < prevChecked.length ? prevChecked[i] : false,
        ]);
      case TextStoryBoardCardKind.meters:
        final parsed = <TextStoryBoardMeter>[];
        for (final line in rawBody.split(RegExp(r'\r?\n'))) {
          final trimmed = line.trim();
          if (trimmed.isEmpty) continue;
          final parts = trimmed.split('|');
          final tone = parts.length > 1 ? parts[1].trim() : 'accent';
          final main = parts[0].trim();
          final colon = main.indexOf(':');
          final cnColon = main.indexOf('：');
          final idx = (colon >= 0 && (cnColon < 0 || colon < cnColon))
              ? colon
              : cnColon;
          if (idx <= 0) continue;
          final label = main.substring(0, idx).trim();
          final rhs = main.substring(idx + 1).trim();
          final match = RegExp(
            r'^(-?\d+(?:\.\d+)?)\s*/\s*(\d+(?:\.\d+)?)(?:\s+(.+))?$',
          ).firstMatch(rhs);
          if (match == null) continue;
          final val = double.tryParse(match.group(1)!) ?? 0;
          final max = double.tryParse(match.group(2)!) ?? 100;
          final unit = (match.group(3) ?? '').trim();
          if (label.isNotEmpty && max > 0) {
            parsed.add(
              TextStoryBoardMeter(
                label: label,
                value: val,
                max: max,
                unit: unit,
                tone: tone.isEmpty ? 'accent' : tone,
              ),
            );
          }
        }
        meters = List.unmodifiable(parsed);
      case TextStoryBoardCardKind.svg:
        svg = SceneHtmlSanitizer.sanitizeBoardSvg(rawBody) ?? rawBody.trim();
        if (summary.isEmpty) summary = title;
      case TextStoryBoardCardKind.scene:
        summary = rawBody.trim();
    }

    Navigator.pop(
      context,
      TextStoryBoardCard(
        id: id,
        title: title,
        kind: _kind,
        text: text,
        items: items,
        entries: entries,
        checked: checked,
        meters: meters,
        svg: svg,
        html: editing?.html ?? '',
        previousHtml: editing?.previousHtml ?? '',
        summary: summary,
        sceneState: editing?.sceneState ?? const {},
        stateSchema: editing?.stateSchema ?? const {},
        actionsEmitted: editing?.actionsEmitted ?? const [],
        forgeSessionFile: editing?.forgeSessionFile,
        icon: _icon,
        tone: _tone,
        titleBorder: _titleBorder,
        titleFill: _titleFill,
        collapsed: editing?.collapsed ?? false,
        pinToContext: _pinned,
        updatedAt: DateTime.now(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.ui;
    const editableKinds = [
      TextStoryBoardCardKind.text,
      TextStoryBoardCardKind.tags,
      TextStoryBoardCardKind.kv,
      TextStoryBoardCardKind.list,
      TextStoryBoardCardKind.meters,
      TextStoryBoardCardKind.svg,
    ];
    final hint = switch (_kind) {
      TextStoryBoardCardKind.text => 'Freeform notes, current scene summary...',
      TextStoryBoardCardKind.tags => 'Comma or newline separated tags',
      TextStoryBoardCardKind.kv => 'Key: Value (one per line)',
      TextStoryBoardCardKind.list => 'One checklist item per line',
      TextStoryBoardCardKind.meters => 'SAN: 82/100 | accent (one per line)',
      TextStoryBoardCardKind.svg => '<svg viewBox="0 0 240 120">...</svg>',
      TextStoryBoardCardKind.scene => 'Scene summary',
    };
    return AlertDialog(
      backgroundColor: c.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.border),
      ),
      title: Text(
        widget.editing == null
            ? l.textStudio_boardAddCard
            : widget.editing!.title,
        style: UiText.sans(14, weight: FontWeight.w600, color: c.ink),
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            _LabeledDialogField(
              label: l.textStudio_loreName,
              controller: _titleCtrl,
              autofocus: true,
            ),
            if (editableKinds.contains(_kind))
              UiSegmented<TextStoryBoardCardKind>(
                values: editableKinds,
                selected: _kind,
                height: 28,
                itemPadding: 7,
                labelOf: (k) => switch (k) {
                  TextStoryBoardCardKind.text => 'Text',
                  TextStoryBoardCardKind.tags => 'Tags',
                  TextStoryBoardCardKind.kv => 'KV',
                  TextStoryBoardCardKind.list => 'List',
                  TextStoryBoardCardKind.meters => 'Meters',
                  TextStoryBoardCardKind.svg => 'SVG',
                  TextStoryBoardCardKind.scene => 'Scene',
                },
                onChanged: (k) => setState(() => _kind = k),
              ),
            TextStudioInputField(
              controller: _bodyCtrl,
              hint: hint,
              minLines: 4,
              maxLines: 7,
            ),
            // #1 可选像素图标、颜色、边框与填充自定义
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: c.panel,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final key in _quickIcons)
                        InkWell(
                          onTap: () => setState(() => _icon = key),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _icon == key
                                  ? c.accent.withValues(alpha: .16)
                                  : c.control,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: _icon == key ? c.accent : c.border,
                              ),
                            ),
                            child: key.isEmpty
                                ? Icon(
                                    Icons.block_rounded,
                                    size: 12,
                                    color: c.faint,
                                  )
                                : TextPixelIcon(
                                    iconKey: key,
                                    size: 13,
                                    color: _tone.isNotEmpty
                                        ? resolveNarrativeToneColor(c, _tone)
                                        : c.ink,
                                  ),
                          ),
                        ),
                    ],
                  ),
                  Row(
                    spacing: 6,
                    children: [
                      for (final hex in _quickTones)
                        InkWell(
                          onTap: () => setState(() => _tone = hex),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            width: 20,
                            height: 20,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: hex.isEmpty
                                  ? c.control
                                  : resolveNarrativeToneColor(c, hex),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: _tone == hex ? c.ink : c.border,
                                width: _tone == hex ? 1.8 : 1,
                              ),
                            ),
                            child: hex.isEmpty
                                ? Icon(
                                    Icons.format_color_reset_rounded,
                                    size: 11,
                                    color: c.muted,
                                  )
                                : null,
                          ),
                        ),
                      const Spacer(),
                      InkWell(
                        onTap: () =>
                            setState(() => _titleBorder = !_titleBorder),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _titleBorder
                                ? c.accent.withValues(alpha: .16)
                                : c.control,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: _titleBorder ? c.accent : c.border,
                            ),
                          ),
                          child: Text(
                            'B',
                            style: UiText.mono(
                              10.5,
                              weight: FontWeight.w600,
                              color: _titleBorder ? c.ink : c.muted,
                            ),
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () => setState(() => _titleFill = !_titleFill),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _titleFill
                                ? c.accent.withValues(alpha: .16)
                                : c.control,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: _titleFill ? c.accent : c.border,
                            ),
                          ),
                          child: Text(
                            'F',
                            style: UiText.mono(
                              10.5,
                              weight: FontWeight.w600,
                              color: _titleFill ? c.ink : c.muted,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _pinned = !_pinned),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l.textStudio_boardPinContext,
                        style: UiText.sans(11.5, color: c.muted),
                      ),
                    ),
                    UiSwitch(value: _pinned),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.common_cancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(l.common_confirm),
        ),
      ],
    );
  }
}

/// B10-4：「模块化静态预设」延伸胶囊托盘。
/// 顶部展示标题、实时启用统计与「编辑」入口；下方直接以胶囊呈现当前启用的模块，
/// 悬停预览正文与 token，点击直达该模块编辑，右侧 × 可就地停用。
class _PromptModulesInlineTray extends StatelessWidget {
  const _PromptModulesInlineTray({
    required this.modules,
    required this.onOpenEditor,
    required this.onDisableModule,
  });

  final List<TextPromptModule> modules;
  final ValueChanged<String?> onOpenEditor;
  final ValueChanged<String> onDisableModule;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final enabled = modules.where((m) => m.enabled).toList();
    final enabledTokens = enabled.fold<int>(
      0,
      (sum, m) => sum + estimateTextTokens(m.content),
    );
    final summaryText = enabled.isNotEmpty
        ? '${enabled.length}/${modules.length} · ${enabledTokens}t'
        : (modules.isNotEmpty ? '0/${modules.length}' : '未启用');

    return Container(
      key: const Key('text-studio-modules-tray'),
      decoration: BoxDecoration(
        color: c.control.withValues(alpha: c.dark ? .72 : .65),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: const Key('text-studio-configure-modules-btn'),
            onTap: () => onOpenEditor(null),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
              child: Row(
                spacing: 6,
                children: [
                  Icon(
                    Icons.view_module_outlined,
                    size: 13.5,
                    color: enabled.isNotEmpty ? c.accent : c.muted,
                  ),
                  Text(
                    '模块化静态预设',
                    style: UiText.sans(
                      11.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Text(
                      summaryText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.mono(
                        10,
                        color: enabled.isNotEmpty ? c.ok : c.faint,
                      ),
                    ),
                  ),
                  Text(
                    '编辑',
                    style: UiText.sans(
                      11,
                      weight: FontWeight.w600,
                      color: c.accent,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            height: 1,
            color: c.border.withValues(alpha: .72),
          ),
          Container(
            color: c.card,
            padding: const EdgeInsets.fromLTRB(8, 7, 8, 8),
            child: enabled.isEmpty
                ? InkWell(
                    onTap: () => onOpenEditor(null),
                    borderRadius: BorderRadius.circular(5),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 2,
                      ),
                      child: Text(
                        modules.isEmpty
                            ? '暂未启用预设模块 · 点击编辑添加或载入模板'
                            : '已有 ${modules.length} 个模块但均未启用',
                        style: UiText.sans(10.5, color: c.faint),
                      ),
                    ),
                  )
                : Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: [
                      for (final m in enabled)
                        _PromptModuleCapsulePill(
                          module: m,
                          onTap: () => onOpenEditor(m.id),
                          onDisable: () => onDisableModule(m.id),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _PromptModuleCapsulePill extends StatefulWidget {
  const _PromptModuleCapsulePill({
    required this.module,
    required this.onTap,
    required this.onDisable,
  });

  final TextPromptModule module;
  final VoidCallback onTap;
  final VoidCallback onDisable;

  @override
  State<_PromptModuleCapsulePill> createState() =>
      _PromptModuleCapsulePillState();
}

class _PromptModuleCapsulePillState extends State<_PromptModuleCapsulePill> {
  var _hover = false;
  var _closeHover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final m = widget.module;
    final title = m.name.trim().isEmpty ? '未命名模块' : m.name.trim();
    final body = m.content.trim();
    final tokens = estimateTextTokens(body);
    final preview = body.isEmpty
        ? '（空白模块）'
        : (body.length > 140 ? '${body.substring(0, 140)}…' : body);

    return Tooltip(
      waitDuration: const Duration(milliseconds: 260),
      message: '$title · $tokens tok\n$preview',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Container(
          key: Key('text-studio-module-pill-${m.id}'),
          height: 23,
          padding: const EdgeInsets.fromLTRB(8, 0, 4, 0),
          decoration: BoxDecoration(
            color: _hover ? c.hover : c.raised,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: _hover ? c.strong : c.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 168),
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      10.5,
                      weight: FontWeight.w500,
                      color: c.ink,
                    ),
                  ),
                ),
              ),
              Tooltip(
                message: '停用此模块',
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => setState(() => _closeHover = true),
                  onExit: (_) => setState(() => _closeHover = false),
                  child: GestureDetector(
                    key: Key('text-studio-module-pill-disable-${m.id}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onDisable,
                    child: Container(
                      width: 15,
                      height: 15,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _closeHover ? c.control : Colors.transparent,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.close_rounded,
                        size: 11,
                        color: _closeHover ? c.ink : c.faint,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
