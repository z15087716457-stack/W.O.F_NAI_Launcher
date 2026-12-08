import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../agent/agent_mark.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_text.dart';
import 'text_studio_contract.dart';
import 'text_studio_engine_badge.dart';
import 'text_studio_widgets.dart';

enum _CodexBucketKind { story, sharedGroup, unassigned }

/// 故事设定库（方案 A）：
/// 左侧按「故事专属 + 共享世界观组 + 未归类/通用」分组管理；
/// 右侧呈现选中故事的设定总档案（Memory / 作者注 / 挂载共享组 / 跳转工坊）与专属词条网格，
/// 支持新建、编辑、删除、单条/批量转移归属及按组导入导出 `.lorebook`。
class TextStudioCodexPage extends StatefulWidget {
  const TextStudioCodexPage({
    super.key,
    required this.data,
    required this.actions,
  });

  final TextStudioViewData data;
  final TextStudioActions actions;

  @override
  State<TextStudioCodexPage> createState() => _TextStudioCodexPageState();
}

class _TextStudioCodexPageState extends State<TextStudioCodexPage> {
  _CodexBucketKind _bucketKind = _CodexBucketKind.story;
  String? _selectedId;
  bool _dossierExpanded = true;
  final _searchCtrl = TextEditingController();
  final _memoryCtrl = TextEditingController();
  final _authorsNoteCtrl = TextEditingController();
  String? _syncedStoryId;

  @override
  void initState() {
    super.initState();
    _ensureValidSelection();
  }

  @override
  void didUpdateWidget(covariant TextStudioCodexPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _ensureValidSelection();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _memoryCtrl.dispose();
    _authorsNoteCtrl.dispose();
    super.dispose();
  }

  void _ensureValidSelection() {
    final stories = widget.data.stories;
    final groups = widget.data.lorebookGroups;
    if (_bucketKind == _CodexBucketKind.story) {
      final exists = stories.any((s) => s.id == _selectedId);
      if (!exists) {
        if (widget.data.activeStory != null) {
          _selectedId = widget.data.activeStory!.id;
        } else if (stories.isNotEmpty) {
          _selectedId = stories.first.id;
        } else {
          _bucketKind = _CodexBucketKind.unassigned;
          _selectedId = null;
        }
      }
    } else if (_bucketKind == _CodexBucketKind.sharedGroup) {
      if (!groups.any((g) => g.id == _selectedId)) {
        if (stories.isNotEmpty) {
          _bucketKind = _CodexBucketKind.story;
          _selectedId = widget.data.activeStory?.id ?? stories.first.id;
        } else {
          _bucketKind = _CodexBucketKind.unassigned;
          _selectedId = null;
        }
      }
    }
    _syncDossierControllers();
  }

  void _syncDossierControllers() {
    if (_bucketKind != _CodexBucketKind.story) return;
    final story = widget.data.stories
        .where((s) => s.id == _selectedId)
        .firstOrNull;
    if (story == null) return;
    if (_syncedStoryId != story.id) {
      _syncedStoryId = story.id;
      _memoryCtrl.text = story.memory;
      _authorsNoteCtrl.text = story.authorsNote;
    }
  }

  List<TextLorebookEntry> _entriesForBucket(
    _CodexBucketKind kind,
    String? id,
  ) {
    return switch (kind) {
      _CodexBucketKind.story => widget.data.lorebooks
          .where((e) => e.storyId == id)
          .toList(),
      _CodexBucketKind.sharedGroup => widget.data.lorebooks
          .where((e) => e.storyId == null && e.groupId == id)
          .toList(),
      _CodexBucketKind.unassigned => widget.data.lorebooks
          .where((e) => e.isUnassigned)
          .toList(),
    };
  }

  Future<void> _openEntryEditor({TextLorebookEntry? existing}) async {
    final c = context.ui;
    final l = context.l10n;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final keysCtrl = TextEditingController(
      text: existing?.keys.join(', ') ?? '',
    );
    final contentCtrl = TextEditingController(text: existing?.content ?? '');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: c.raised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.border),
        ),
        child: SizedBox(
          width: 480,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(
                  existing == null
                      ? l.textStudio_addEntry
                      : existing.name,
                  style: UiText.sans(14, weight: FontWeight.w600, color: c.ink),
                ),
                TextStudioInputField(
                  controller: nameCtrl,
                  hint: l.textStudio_loreName,
                ),
                TextStudioInputField(
                  controller: keysCtrl,
                  hint: l.textStudio_loreKeys,
                ),
                TextStudioInputField(
                  controller: contentCtrl,
                  hint: l.textStudio_loreContent,
                  minLines: 4,
                  maxLines: 8,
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
      final keys = keysCtrl.text
          .split(RegExp(r'[,，]'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (existing != null) {
        widget.actions.onUpdateLorebook(
          existing.copyWith(
            name: nameCtrl.text.trim(),
            keys: List.unmodifiable(keys),
            content: contentCtrl.text.trim(),
          ),
        );
      } else {
        widget.actions.onAddLorebook(
          name: nameCtrl.text.trim(),
          keys: keys,
          content: contentCtrl.text.trim(),
          storyId: _bucketKind == _CodexBucketKind.story ? _selectedId : null,
          groupId: _bucketKind == _CodexBucketKind.sharedGroup
              ? _selectedId
              : null,
        );
      }
    }
    nameCtrl.dispose();
    keysCtrl.dispose();
    contentCtrl.dispose();
  }

  Future<void> _openCreateSharedGroupDialog() async {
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
                  l.textStudio_codexNewGroup,
                  style: UiText.sans(14, weight: FontWeight.w600, color: c.ink),
                ),
                TextStudioInputField(
                  controller: nameCtrl,
                  hint: l.textStudio_codexGroupName,
                ),
                TextStudioInputField(
                  controller: descCtrl,
                  hint: l.textStudio_codexGroupDesc,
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
      widget.actions.onCreateLorebookGroup?.call(
        name: nameCtrl.text.trim(),
        description: descCtrl.text.trim(),
      );
    }
    nameCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _openMoveTargetDialog({
    required List<String> entryIds,
    required String title,
  }) async {
    if (entryIds.isEmpty) return;
    final c = context.ui;
    final l = context.l10n;
    final choice = await showDialog<({String? storyId, String? groupId})>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: c.raised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.border),
        ),
        child: SizedBox(
          width: 380,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Text(
                  title,
                  style: UiText.sans(13.5, weight: FontWeight.w600, color: c.ink),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 4,
                      children: [
                        if (widget.data.stories.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
                            child: Text(
                              l.textStudio_codexStoriesSection,
                              style: UiText.sans(11, color: c.faint),
                            ),
                          ),
                          for (final s in widget.data.stories)
                            _MoveOptionRow(
                              label: s.title,
                              onTap: () => Navigator.pop(ctx, (
                                storyId: s.id,
                                groupId: null,
                              )),
                            ),
                        ],
                        if (widget.data.lorebookGroups.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
                            child: Text(
                              l.textStudio_codexSharedSection,
                              style: UiText.sans(11, color: c.faint),
                            ),
                          ),
                          for (final g in widget.data.lorebookGroups)
                            _MoveOptionRow(
                              label: g.name,
                              leading: Icon(
                                Icons.folder_shared_outlined,
                                size: 14,
                                color: c.muted,
                              ),
                              onTap: () => Navigator.pop(ctx, (
                                storyId: null,
                                groupId: g.id,
                              )),
                            ),
                        ],
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: _MoveOptionRow(
                            label: l.textStudio_codexUnassignedGroup,
                            leading: Icon(
                              Icons.inbox_outlined,
                              size: 14,
                              color: c.faint,
                            ),
                            onTap: () => Navigator.pop(ctx, (
                              storyId: null,
                              groupId: null,
                            )),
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
    );
    if (choice != null) {
      if (entryIds.length == 1) {
        widget.actions.onMoveLorebook?.call(
          entryIds.first,
          storyId: choice.storyId,
          groupId: choice.groupId,
        );
      } else {
        widget.actions.onBatchMoveLorebooks?.call(
          entryIds,
          storyId: choice.storyId,
          groupId: choice.groupId,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final topDragHeight = WindowChromeScope.activeOf(context)
        ? WindowChromeScope.heightOf(context)
        : 8.0;

    final selectedStory = _bucketKind == _CodexBucketKind.story
        ? widget.data.stories.where((s) => s.id == _selectedId).firstOrNull
        : null;
    final selectedGroup = _bucketKind == _CodexBucketKind.sharedGroup
        ? widget.data.lorebookGroups
              .where((g) => g.id == _selectedId)
              .firstOrNull
        : null;
    final bucketEntries = _entriesForBucket(_bucketKind, _selectedId);
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = q.isEmpty
        ? bucketEntries
        : bucketEntries
              .where(
                (e) =>
                    e.name.toLowerCase().contains(q) ||
                    e.content.toLowerCase().contains(q) ||
                    e.keys.any((k) => k.toLowerCase().contains(q)),
              )
              .toList();

    final triggeredIds = {
      for (final e
          in widget.data.contextAssembly?.triggeredLorebooks ??
              const <TextLorebookEntry>[])
        e.id,
    };
    final unassignedEntries = _entriesForBucket(
      _CodexBucketKind.unassigned,
      null,
    );

    final activeTitle = switch (_bucketKind) {
      _CodexBucketKind.story => selectedStory?.title ?? l.textStudio_loreLibraryTitle,
      _CodexBucketKind.sharedGroup =>
        selectedGroup?.name ?? l.textStudio_codexSharedSection,
      _CodexBucketKind.unassigned => l.textStudio_codexUnassignedGroup,
    };

    return ColoredBox(
      key: const Key('text-studio-lorebook-page'),
      color: c.page,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 左侧分组栏（按故事专属 + 共享世界观组 + 未归类池）
          Container(
            key: const Key('text-studio-codex-sidebar'),
            width: 256,
            decoration: BoxDecoration(
              color: c.panel,
              border: Border(right: BorderSide(color: c.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 44,
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.border)),
                  ),
                  child: WindowHeaderDragSurface(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          Text(
                            l.textStudio_loreLibraryTitle,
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
                              '${widget.data.lorebooks.length}',
                              style: UiText.mono(11, color: c.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(8, 10, 8, 12),
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
                        child: Text(
                          l.textStudio_codexStoriesSection,
                          style: UiText.sans(
                            11,
                            weight: FontWeight.w600,
                            color: c.faint,
                          ),
                        ),
                      ),
                      for (final s in widget.data.stories)
                        _CodexSidebarItem(
                          key: Key('codex-group-story-${s.id}'),
                          selected:
                              _bucketKind == _CodexBucketKind.story &&
                              _selectedId == s.id,
                          title: s.title,
                          count: _entriesForBucket(
                            _CodexBucketKind.story,
                            s.id,
                          ).length,
                          onTap: () => setState(() {
                            _bucketKind = _CodexBucketKind.story;
                            _selectedId = s.id;
                            _syncedStoryId = null;
                            _syncDossierControllers();
                          }),
                        ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 2, 4, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                l.textStudio_codexSharedSection,
                                style: UiText.sans(
                                  11,
                                  weight: FontWeight.w600,
                                  color: c.faint,
                                ),
                              ),
                            ),
                            if (widget.actions.onCreateLorebookGroup != null)
                              Tooltip(
                                message: l.textStudio_codexNewGroup,
                                child: InkWell(
                                  key: const Key('codex-new-shared-group'),
                                  onTap: _openCreateSharedGroupDialog,
                                  borderRadius: BorderRadius.circular(5),
                                  child: Padding(
                                    padding: const EdgeInsets.all(3),
                                    child: Icon(
                                      Icons.add_rounded,
                                      size: 15,
                                      color: c.accent,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      for (final g in widget.data.lorebookGroups)
                        _CodexSidebarItem(
                          key: Key('codex-group-shared-${g.id}'),
                          selected:
                              _bucketKind == _CodexBucketKind.sharedGroup &&
                              _selectedId == g.id,
                          title: g.name,
                          count: _entriesForBucket(
                            _CodexBucketKind.sharedGroup,
                            g.id,
                          ).length,
                          leading: Icon(
                            Icons.folder_shared_outlined,
                            size: 14.5,
                            color: c.muted,
                          ),
                          onDelete: widget.actions.onDeleteLorebookGroup != null
                              ? () => widget.actions.onDeleteLorebookGroup!(g.id)
                              : null,
                          onTap: () => setState(() {
                            _bucketKind = _CodexBucketKind.sharedGroup;
                            _selectedId = g.id;
                          }),
                        ),
                      const SizedBox(height: 8),
                      _CodexSidebarItem(
                        key: const Key('codex-group-unassigned'),
                        selected: _bucketKind == _CodexBucketKind.unassigned,
                        title: l.textStudio_codexUnassignedGroup,
                        count: unassignedEntries.length,
                        leading: Icon(
                          Icons.inbox_outlined,
                          size: 14.5,
                          color: c.faint,
                        ),
                        onTap: () => setState(() {
                          _bucketKind = _CodexBucketKind.unassigned;
                          _selectedId = null;
                        }),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // 右侧分组详情 + 词条网格
          Expanded(
            child: Column(
              children: [
                WindowHeaderDragSurface(
                  child: SizedBox(height: topDragHeight, width: double.infinity),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final twoCol = constraints.maxWidth >= 740;
                      return SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 14, 24, 36),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1024),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 16,
                              children: [
                                // 顶部标题 + 按组操作按钮（空白处纳入拖拽热区）
                                WindowHeaderDragSurface(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          spacing: 3,
                                          children: [
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.center,
                                              spacing: 8,
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    activeTitle,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: UiText.sans(
                                                      18,
                                                      weight: FontWeight.w700,
                                                      color: c.ink,
                                                    ).copyWith(
                                                      letterSpacing: -0.3,
                                                    ),
                                                  ),
                                                ),
                                                if (selectedStory != null)
                                                  _CodexFrameworkBadges(
                                                    engines: [
                                                      selectedStory.engine,
                                                    ],
                                                  )
                                                else if (selectedGroup != null)
                                                  const _CodexFrameworkBadges(
                                                    engines: [
                                                      TextStoryEngine
                                                          .officialNai,
                                                      TextStoryEngine
                                                          .thirdParty,
                                                    ],
                                                  ),
                                              ],
                                            ),
                                            Text(
                                              selectedGroup != null &&
                                                      selectedGroup
                                                          .description
                                                          .isNotEmpty
                                                  ? selectedGroup.description
                                                  : l.textStudio_loreLibrarySubtitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: UiText.sans(
                                                12,
                                                color: c.muted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        spacing: 8,
                                        children: [
                                          if (selectedStory != null &&
                                              widget.actions
                                                      .onOpenWorkbenchForStory !=
                                                  null)
                                            UiChipButton(
                                              height: 30,
                                              onPressed: () => widget.actions
                                                  .onOpenWorkbenchForStory!(
                                                selectedStory.id,
                                              ),
                                              children: [
                                                const Icon(
                                                  Icons.open_in_new_rounded,
                                                  size: 13.5,
                                                ),
                                                Text(
                                                  l.textStudio_codexOpenWorkbench,
                                                ),
                                              ],
                                            ),
                                          UiChipButton(
                                            height: 30,
                                            onPressed: () {
                                              if (widget.actions
                                                      .onImportLorebookScoped !=
                                                  null) {
                                                widget.actions
                                                    .onImportLorebookScoped!(
                                                  storyId:
                                                      _bucketKind ==
                                                          _CodexBucketKind.story
                                                      ? _selectedId
                                                      : null,
                                                  groupId:
                                                      _bucketKind ==
                                                          _CodexBucketKind
                                                              .sharedGroup
                                                      ? _selectedId
                                                      : null,
                                                );
                                              } else {
                                                widget.actions
                                                    .onImportLorebook();
                                              }
                                            },
                                            children: [
                                              Text(l.textStudio_importLorebook),
                                            ],
                                          ),
                                          UiChipButton(
                                            height: 30,
                                            onPressed: () {
                                              if (widget.actions
                                                      .onExportLorebookScoped !=
                                                  null) {
                                                widget.actions
                                                    .onExportLorebookScoped!(
                                                  filePrefix: activeTitle,
                                                  entries: bucketEntries,
                                                );
                                              } else {
                                                widget.actions
                                                    .onExportLorebook();
                                              }
                                            },
                                            children: [
                                              Text(l.textStudio_exportLorebook),
                                            ],
                                          ),
                                          UiChipButton(
                                            key: const Key('codex-add-entry'),
                                            height: 30,
                                            primary: true,
                                            onPressed: () => _openEntryEditor(),
                                            children: [
                                              Text('+ ${l.textStudio_addEntry}'),
                                            ],
                                          ),
                                          if (widget.actions.onToggleAgent !=
                                              null)
                                            AgentToggleButton(
                                              expanded: widget.data.agentOpen,
                                              badge: widget.data.agentBadge,
                                              tooltip:
                                                  l.textStudio_agentToggleTooltip,
                                              onPressed:
                                                  widget.actions.onToggleAgent!,
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),

                                // 选中故事时：可折叠「故事设定档案」（Memory / 作者注 / 挂载共享世界观组）
                                if (selectedStory != null)
                                  _buildStoryDossier(context, selectedStory),

                                // 选中未归类组且有历史散落词条：提供一键批量归入故事按钮
                                if (_bucketKind ==
                                        _CodexBucketKind.unassigned &&
                                    unassignedEntries.isNotEmpty &&
                                    widget.data.stories.isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 9,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.raised,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: c.border),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.drive_file_move_outlined,
                                          size: 16,
                                          color: c.accent,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            '${l.textStudio_codexUnassignedGroup} (${unassignedEntries.length})',
                                            style: UiText.sans(
                                              12,
                                              color: c.muted,
                                            ),
                                          ),
                                        ),
                                        UiChipButton(
                                          key: const Key(
                                            'codex-batch-move-unassigned',
                                          ),
                                          height: 28,
                                          onPressed: () =>
                                              _openMoveTargetDialog(
                                                entryIds: unassignedEntries
                                                    .map((e) => e.id)
                                                    .toList(),
                                                title: l
                                                    .textStudio_codexBatchMoveUnassigned,
                                              ),
                                          children: [
                                            Text(
                                              l.textStudio_codexBatchMoveUnassigned,
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),

                                // 组内词条搜索框
                                TextStudioInputField(
                                  controller: _searchCtrl,
                                  hint: l.textStudio_loreSearch,
                                  onChanged: (_) => setState(() {}),
                                ),

                                if (filtered.isEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 36,
                                      horizontal: 20,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.card,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: c.border),
                                    ),
                                    child: Text(
                                      l.textStudio_codexEmptyGroup,
                                      textAlign: TextAlign.center,
                                      style: UiText.sans(12.5, color: c.faint),
                                    ),
                                  )
                                else if (twoCol)
                                  Column(
                                    spacing: 12,
                                    children: [
                                      for (
                                        var i = 0;
                                        i < filtered.length;
                                        i += 2
                                      )
                                        IntrinsicHeight(
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            spacing: 12,
                                            children: [
                                              Expanded(
                                                child: _buildEntryCard(
                                                  context,
                                                  filtered[i],
                                                  triggeredIds.contains(
                                                        filtered[i].id,
                                                      ) &&
                                                      filtered[i].enabled,
                                                ),
                                              ),
                                              if (i + 1 < filtered.length)
                                                Expanded(
                                                  child: _buildEntryCard(
                                                    context,
                                                    filtered[i + 1],
                                                    triggeredIds.contains(
                                                          filtered[i + 1].id,
                                                        ) &&
                                                        filtered[i + 1].enabled,
                                                  ),
                                                )
                                              else
                                                const Expanded(
                                                  child: SizedBox.shrink(),
                                                ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  )
                                else
                                  Column(
                                    spacing: 12,
                                    children: [
                                      for (final e in filtered)
                                        _buildEntryCard(
                                          context,
                                          e,
                                          triggeredIds.contains(e.id) &&
                                              e.enabled,
                                        ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStoryDossier(BuildContext context, TextStory story) {
    final c = context.ui;
    final l = context.l10n;
    final sharedGroups = widget.data.lorebookGroups;
    return Container(
      key: const Key('text-studio-codex-dossier'),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _dossierExpanded = !_dossierExpanded),
            borderRadius: BorderRadius.circular(11),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Text(
                    l.textStudio_codexStoryDossier,
                    style: UiText.sans(
                      12.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    story.isOfficialEngine
                        ? l.textStudio_engineOfficial
                        : l.textStudio_engineThirdParty,
                    style: UiText.mono(11, color: c.faint),
                  ),
                  const Spacer(),
                  Icon(
                    _dossierExpanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 16,
                    color: c.muted,
                  ),
                ],
              ),
            ),
          ),
          if (_dossierExpanded) ...[
            Divider(height: 1, color: c.border),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 12,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 5,
                          children: [
                            Text(
                              l.textStudio_memoryTitle,
                              style: UiText.sans(11.5, color: c.muted),
                            ),
                            TextStudioInputField(
                              controller: _memoryCtrl,
                              minLines: 2,
                              maxLines: 4,
                              onChanged: (v) => widget
                                  .actions
                                  .onUpdateStoryMemoryById
                                  ?.call(story.id, v),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 5,
                          children: [
                            Text(
                              l.textStudio_authorsNoteTitle,
                              style: UiText.sans(11.5, color: c.muted),
                            ),
                            TextStudioInputField(
                              controller: _authorsNoteCtrl,
                              minLines: 2,
                              maxLines: 4,
                              onChanged: (v) => widget
                                  .actions
                                  .onUpdateStoryAuthorsNoteById
                                  ?.call(story.id, v),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (sharedGroups.isNotEmpty)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Text(
                          l.textStudio_codexMountSharedGroups,
                          style: UiText.sans(11.5, color: c.muted),
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final g in sharedGroups)
                              _MountGroupChip(
                                label: g.name,
                                mounted: story.attachedLoreGroupIds.contains(
                                  g.id,
                                ),
                                onTap: () => widget
                                    .actions
                                    .onToggleStoryLoreGroup
                                    ?.call(story.id, g.id),
                              ),
                          ],
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEntryCard(
    BuildContext context,
    TextLorebookEntry entry,
    bool triggered,
  ) {
    final c = context.ui;
    final l = context.l10n;
    return Container(
      key: Key('codex-entry-${entry.id}'),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  entry.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(14, weight: FontWeight.w600, color: c.ink),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: c.control,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: triggered
                        ? c.strong.withValues(alpha: .45)
                        : c.border,
                  ),
                ),
                child: Text(
                  '${triggered ? l.textStudio_loreHitCurrentStory : l.textStudio_loreIdle} · ${entry.estimatedTokens} tok',
                  style: UiText.mono(11, color: triggered ? c.ink : c.muted),
                ),
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: l.textStudio_codexMoveToGroup,
                child: InkWell(
                  onTap: () => _openMoveTargetDialog(
                    entryIds: [entry.id],
                    title: l.textStudio_codexMoveToGroup,
                  ),
                  borderRadius: BorderRadius.circular(5),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.drive_file_move_outlined,
                      size: 14.5,
                      color: c.muted,
                    ),
                  ),
                ),
              ),
              Tooltip(
                message: l.common_edit,
                child: InkWell(
                  onTap: () => _openEntryEditor(existing: entry),
                  borderRadius: BorderRadius.circular(5),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.edit_outlined,
                      size: 14.5,
                      color: c.muted,
                    ),
                  ),
                ),
              ),
              Tooltip(
                message: l.common_delete,
                child: InkWell(
                  onTap: () => widget.actions.onDeleteLorebook(entry.id),
                  borderRadius: BorderRadius.circular(5),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.delete_outline_rounded,
                      size: 14.5,
                      color: c.muted,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => widget.actions.onToggleLorebook(entry.id),
                  child: UiSwitch(value: entry.enabled),
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final k in entry.keys)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: c.control,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(k, style: UiText.mono(11, color: c.ink)),
                ),
            ],
          ),
          Text(
            entry.content,
            style: UiText.sans(12, color: c.muted, height: 1.6),
          ),
        ],
      ),
    );
  }
}

class _CodexSidebarItem extends StatefulWidget {
  const _CodexSidebarItem({
    super.key,
    required this.selected,
    required this.title,
    required this.count,
    this.leading,
    required this.onTap,
    this.onDelete,
  });

  final bool selected;
  final String title;
  final int count;
  final Widget? leading;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  State<_CodexSidebarItem> createState() => _CodexSidebarItemState();
}

class _CodexSidebarItemState extends State<_CodexSidebarItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 3),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          decoration: BoxDecoration(
            color: widget.selected
                ? c.raised
                : (_hover ? c.hover.withValues(alpha: .5) : Colors.transparent),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: widget.selected ? c.border : Colors.transparent,
            ),
          ),
          child: Row(
            spacing: 8,
            children: [
              if (widget.leading != null) widget.leading!,
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    12,
                    weight: widget.selected ? FontWeight.w600 : FontWeight.w500,
                    color: widget.selected ? c.ink : c.muted,
                  ),
                ),
              ),
              if (_hover && widget.onDelete != null)
                InkWell(
                  onTap: widget.onDelete,
                  borderRadius: BorderRadius.circular(4),
                  child: Icon(Icons.delete_outline, size: 13.5, color: c.muted),
                )
              else
                Text(
                  '${widget.count}',
                  style: UiText.mono(11, color: c.faint),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MoveOptionRow extends StatefulWidget {
  const _MoveOptionRow({
    required this.label,
    this.leading,
    required this.onTap,
  });

  final String label;
  final Widget? leading;
  final VoidCallback onTap;

  @override
  State<_MoveOptionRow> createState() => _MoveOptionRowState();
}

class _MoveOptionRowState extends State<_MoveOptionRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: _hover ? c.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            spacing: 8,
            children: [
              if (widget.leading != null) widget.leading!,
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(12, color: c.ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CodexFrameworkBadges extends StatelessWidget {
  const _CodexFrameworkBadges({required this.engines});

  final List<TextStoryEngine> engines;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        for (final engine in engines)
          Tooltip(
            message: engine == TextStoryEngine.officialNai
                ? l.textStudio_engineOfficial
                : l.textStudio_engineThirdParty,
            child: Container(
              key: Key('codex-header-engine-${engine.name}'),
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.raised,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: c.border),
              ),
              child: TextStoryEngineBadge(
                engine: engine,
                forcePiIcon: true,
                size: 13.5,
              ),
            ),
          ),
      ],
    );
  }
}

class _MountGroupChip extends StatelessWidget {
  const _MountGroupChip({
    required this.label,
    required this.mounted,
    required this.onTap,
  });

  final String label;
  final bool mounted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: mounted ? c.accent.withValues(alpha: .14) : c.control,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: mounted ? c.accent : c.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              Icon(
                mounted ? Icons.check_rounded : Icons.add_rounded,
                size: 13,
                color: mounted ? c.accent : c.muted,
              ),
              Text(
                label,
                style: UiText.sans(
                  11.5,
                  weight: mounted ? FontWeight.w600 : FontWeight.w500,
                  color: mounted ? c.accent : c.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
