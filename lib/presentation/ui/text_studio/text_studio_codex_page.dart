import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../agent/agent_mark.dart';
import '../kit/ui_block_pill.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_svg_icon.dart';
import '../kit/ui_text.dart';
import 'text_codex_icons.dart';
import 'text_studio_character_workbench.dart';
import 'text_studio_codex_assets_views.dart';
import 'text_studio_contract.dart';
import 'text_studio_engine_badge.dart';
import 'text_studio_v2_dialogs.dart';
import 'text_studio_widgets.dart';

enum _CodexBucketKind { personas, story, sharedGroup, unassigned }

enum _PersonaLibraryFilter { all, characters, entities, withSprites, activeStory }

/// 故事设定库（3.1 独立资产库）：
/// 左侧按「全局资产库（角色与实体库 / 通用素材库）+ 世界与设定包（可自定义排序与文件夹收纳、支持轻量世界书与完整设定项目两级）」组织，
/// 与故事工坊会话记录生命周期彻底解耦，删会话绝不删库。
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
  _CodexBucketKind _bucketKind = _CodexBucketKind.sharedGroup;
  CodexSubTab _subTab = CodexSubTab.lore;
  String? _selectedId;
  String? _editingPersonaId;
  String? _draggingPackId;
  String? _draggingFolderId;
  _PersonaLibraryFilter _personaFilter = _PersonaLibraryFilter.all;
  bool _dossierExpanded = true;
  String? _categoryFilter;
  LorebookTriggerMode? _triggerFilter;
  final _searchCtrl = TextEditingController();
  final _personaSearchCtrl = TextEditingController();
  final _memoryCtrl = TextEditingController();
  final _authorsNoteCtrl = TextEditingController();
  String? _syncedStoryId;
  String _lastSyncedMemory = '';
  String _lastSyncedAuthorsNote = '';

  @override
  void initState() {
    super.initState();
    _consumeJumpTarget();
    _ensureValidSelection();
  }

  @override
  void didUpdateWidget(covariant TextStudioCodexPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.data.initialCodexPersonaId != null &&
        widget.data.initialCodexPersonaId !=
            oldWidget.data.initialCodexPersonaId) {
      _consumeJumpTarget();
    }
    if (widget.data.initialCodexSection != null &&
        widget.data.initialCodexSection !=
            oldWidget.data.initialCodexSection) {
      _consumeSectionJump();
    }
    _ensureValidSelection();
  }

  void _consumeJumpTarget() {
    final target = widget.data.initialCodexPersonaId;
    if (target != null && target.isNotEmpty) {
      _bucketKind = _CodexBucketKind.personas;
      _selectedId = null;
      if (target != '__list__' &&
          widget.data.personas.any((p) => p.id == target)) {
        _editingPersonaId = target;
      } else {
        _editingPersonaId = null;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.actions.onConsumeCodexPersonaJump?.call();
      });
    }
    _consumeSectionJump();
  }

  void _consumeSectionJump() {
    final sec = widget.data.initialCodexSection;
    if (sec == null || sec.isEmpty) return;
    final parts = sec.split(':');
    if (parts.length == 3 && parts[0] == 'story') {
      final story = widget.data.stories
          .where((s) => s.id == parts[1])
          .firstOrNull;
      final firstMountedProject = story?.attachedLoreGroupIds
          .map(
            (gid) => widget.data.lorebookGroups
                .where((g) => g.id == gid && g.isFullProject)
                .firstOrNull,
          )
          .whereType<TextLorebookGroup>()
          .firstOrNull;
      final desiredTab = switch (parts[2]) {
        'backdrops' => CodexSubTab.backdrops,
        'audio' => CodexSubTab.audio,
        'characters' => CodexSubTab.characters,
        _ => CodexSubTab.lore,
      };
      if (firstMountedProject != null) {
        _bucketKind = _CodexBucketKind.sharedGroup;
        _selectedId = firstMountedProject.id;
        _editingPersonaId = null;
        _subTab = desiredTab;
      } else {
        _bucketKind = _CodexBucketKind.unassigned;
        _selectedId = null;
        _editingPersonaId = null;
        _subTab = desiredTab == CodexSubTab.characters
            ? CodexSubTab.audio
            : desiredTab;
      }
    } else if (parts.length == 2 && parts[0] == 'general') {
      _bucketKind = _CodexBucketKind.unassigned;
      _selectedId = null;
      _editingPersonaId = null;
      _subTab = switch (parts[1]) {
        'audio' => CodexSubTab.audio,
        'lore' => CodexSubTab.lore,
        _ => CodexSubTab.backdrops,
      };
    } else if ((parts.length == 2 || parts.length == 3) &&
        parts[0] == 'group') {
      final matched = widget.data.lorebookGroups
          .where((g) => g.id == parts[1])
          .firstOrNull;
      if (matched != null) {
        _bucketKind = _CodexBucketKind.sharedGroup;
        _selectedId = parts[1];
        _editingPersonaId = null;
        final tabKey = parts.length == 3 ? parts[2] : 'lore';
        _subTab = matched.isLightweightLorebook
            ? CodexSubTab.lore
            : switch (tabKey) {
                'backdrops' => CodexSubTab.backdrops,
                'audio' => CodexSubTab.audio,
                'characters' => CodexSubTab.characters,
                _ => CodexSubTab.lore,
              };
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.actions.onConsumeCodexSectionJump?.call();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _personaSearchCtrl.dispose();
    _memoryCtrl.dispose();
    _authorsNoteCtrl.dispose();
    super.dispose();
  }

  void _ensureValidSelection() {
    final groups = widget.data.lorebookGroups;
    if (_bucketKind == _CodexBucketKind.story) {
      // 3.1 设定库彻底独立于故事会话，自动落到独立设定包或通用素材库
      if (groups.isNotEmpty) {
        _bucketKind = _CodexBucketKind.sharedGroup;
        _selectedId = groups.first.id;
      } else {
        _bucketKind = _CodexBucketKind.unassigned;
        _selectedId = null;
        _subTab = CodexSubTab.audio;
      }
    } else if (_bucketKind == _CodexBucketKind.sharedGroup) {
      if (!groups.any((g) => g.id == _selectedId)) {
        if (groups.isNotEmpty) {
          _selectedId = groups.first.id;
        } else {
          _bucketKind = _CodexBucketKind.unassigned;
          _selectedId = null;
          _subTab = CodexSubTab.audio;
        }
      }
    }
    if (_editingPersonaId != null &&
        !widget.data.personas.any((p) => p.id == _editingPersonaId)) {
      _editingPersonaId = null;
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
      _lastSyncedMemory = story.memory;
      _lastSyncedAuthorsNote = story.authorsNote;
      _memoryCtrl.text = story.memory;
      _authorsNoteCtrl.text = story.authorsNote;
    } else {
      if (story.memory != _lastSyncedMemory) {
        _lastSyncedMemory = story.memory;
        if (_memoryCtrl.text != story.memory) {
          _memoryCtrl.text = story.memory;
        }
      }
      if (story.authorsNote != _lastSyncedAuthorsNote) {
        _lastSyncedAuthorsNote = story.authorsNote;
        if (_authorsNoteCtrl.text != story.authorsNote) {
          _authorsNoteCtrl.text = story.authorsNote;
        }
      }
    }
  }

  List<TextLorebookEntry> _entriesForBucket(
    _CodexBucketKind kind,
    String? id,
  ) {
    return switch (kind) {
      _CodexBucketKind.personas => const [],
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

  Future<void> _createAndOpenCharacter() async {
    final created = widget.actions.onCreatePersona?.call(
      name: '新角色',
      kind: TextPersonaKind.character,
      summary: '',
      description: '',
      povHint: '',
      isDefault: false,
    );
    if (created != null) {
      setState(() {
        _bucketKind = _CodexBucketKind.personas;
        _editingPersonaId = created.id;
      });
      return;
    }
    await _openPersonaEditor();
  }

  Future<void> _openPersonaEditor({TextPersona? existing}) async {
    if (existing != null) {
      setState(() {
        _bucketKind = _CodexBucketKind.personas;
        _editingPersonaId = existing.id;
      });
      return;
    }
    final result = await showDialog<TextPersona>(
      context: context,
      builder: (_) => TextStudioPersonaEditorDialog(initial: existing),
    );
    if (result == null) return;
    widget.actions.onCreatePersona?.call(
      name: result.name,
      summary: result.summary,
      description: result.description,
      povHint: result.povHint,
      isDefault: result.isDefault,
    );
  }

  List<String> _effectiveCategoriesForCurrentBucket(
    List<TextLorebookEntry> bucketEntries,
  ) {
    final defined = switch (_bucketKind) {
      _CodexBucketKind.story =>
        widget.data.stories
            .where((s) => s.id == _selectedId)
            .firstOrNull
            ?.lorebookCategories ??
            LorebookCategories.defaultCategories,
      _CodexBucketKind.sharedGroup =>
        widget.data.lorebookGroups
            .where((g) => g.id == _selectedId)
            .firstOrNull
            ?.lorebookCategories ??
            LorebookCategories.defaultCategories,
      _CodexBucketKind.unassigned =>
        widget.data.generalAssets.lorebookCategories,
      _ => LorebookCategories.defaultCategories,
    };
    return LorebookCategories.effectiveCategories(
      defined: defined,
      entries: bucketEntries,
    );
  }

  Map<String, String> _categoryIconsForCurrentBucket() => switch (_bucketKind) {
    _CodexBucketKind.story =>
      widget.data.stories
              .where((s) => s.id == _selectedId)
              .firstOrNull
              ?.lorebookCategoryIcons ??
          const {},
    _CodexBucketKind.sharedGroup =>
      widget.data.lorebookGroups
              .where((g) => g.id == _selectedId)
              .firstOrNull
              ?.lorebookCategoryIcons ??
          const {},
    _CodexBucketKind.unassigned =>
      widget.data.generalAssets.lorebookCategoryIcons,
    _ => const {},
  };

  Future<void> _openManageCategoriesDialog({
    required String scopeTitle,
    required List<String> categories,
    required List<TextLorebookEntry> bucketEntries,
    String? storyId,
    String? groupId,
  }) async {
    final counts = <String, int>{};
    for (final e in bucketEntries) {
      if (e.category.isNotEmpty) {
        counts[e.category] = (counts[e.category] ?? 0) + 1;
      }
    }
    final result = await showDialog<LoreCategoriesEditResult>(
      context: context,
      builder: (_) => TextStudioLoreCategoriesDialog(
        scopeTitle: scopeTitle,
        initialCategories: categories,
        initialCategoryIcons: _categoryIconsForCurrentBucket(),
        entryCounts: counts,
      ),
    );
    if (result == null) return;
    widget.actions.onUpdateLorebookCategories?.call(
      storyId: storyId,
      groupId: groupId,
      categories: result.categories,
      categoryIcons: result.categoryIcons,
      renames: result.renames,
      deleted: result.deleted,
    );
    if (_categoryFilter != null && _categoryFilter!.isNotEmpty) {
      if (result.renames.containsKey(_categoryFilter)) {
        setState(() => _categoryFilter = result.renames[_categoryFilter]);
      } else if (result.deleted.contains(_categoryFilter) ||
          !result.categories.contains(_categoryFilter)) {
        setState(() => _categoryFilter = null);
      }
    }
  }

  Future<void> _openEntryEditor({TextLorebookEntry? existing}) async {
    final selectedStory = _bucketKind == _CodexBucketKind.story
        ? widget.data.stories.where((s) => s.id == _selectedId).firstOrNull
        : null;
    final bucketEntries = _entriesForBucket(_bucketKind, _selectedId);
    final availableCategories = _effectiveCategoriesForCurrentBucket(
      bucketEntries,
    );
    final isOfficialNai = selectedStory?.isOfficialEngine == true;
    final result = await showDialog<TextLorebookEntry>(
      context: context,
      builder: (_) => TextStudioLorebookEditorDialog(
        initialEntry: existing,
        defaultStoryId: _bucketKind == _CodexBucketKind.story
            ? _selectedId
            : null,
        defaultGroupId: _bucketKind == _CodexBucketKind.sharedGroup
            ? _selectedId
            : null,
        availableCategories: availableCategories,
        categoryIcons: _categoryIconsForCurrentBucket(),
        isOfficialNai: isOfficialNai,
        onConvertToPersona:
            !isOfficialNai &&
                existing != null &&
                widget.actions.onConvertLoreToPersona != null
            ? () => widget.actions.onConvertLoreToPersona!(existing.id)
            : null,
      ),
    );
    if (result == null) return;
    if (existing != null) {
      widget.actions.onUpdateLorebook(result);
    } else if (widget.actions.onAddLorebookEntry != null) {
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
  }

  Future<void> _openCreatePackDialog({
    TextCodexPackKind initialKind = TextCodexPackKind.project,
    String? folderId,
  }) async {
    final c = context.ui;
    final l = context.l10n;
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    var kind = initialKind;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => Dialog(
          backgroundColor: c.raised,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: c.border),
          ),
          child: SizedBox(
            width: 420,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Text(
                    kind == TextCodexPackKind.lorebook
                        ? '新建轻量世界书'
                        : '新建完整设定项目',
                    style: UiText.sans(
                      14,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: _CodexKindCard(
                          selected: kind == TextCodexPackKind.lorebook,
                          iconKind: TextCodexIconKind.lightLorebook,
                          title: '轻量世界书',
                          subtitle: '纯词条包，适合散装世界书',
                          onTap: () => setDialog(
                            () => kind = TextCodexPackKind.lorebook,
                          ),
                        ),
                      ),
                      Expanded(
                        child: _CodexKindCard(
                          selected: kind == TextCodexPackKind.project,
                          iconKind: TextCodexIconKind.worldProject,
                          title: '完整设定项目',
                          subtitle: '含世界书、场景、音频与角色',
                          onTap: () => setDialog(
                            () => kind = TextCodexPackKind.project,
                          ),
                        ),
                      ),
                    ],
                  ),
                  TextStudioInputField(
                    controller: nameCtrl,
                    hint: kind == TextCodexPackKind.lorebook
                        ? '例如：现代刑侦术语表 / 克苏鲁检定规则'
                        : l.textStudio_codexGroupName,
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
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      if (widget.actions.onCreateCodexPack != null) {
        final created = widget.actions.onCreateCodexPack!(
          name: nameCtrl.text.trim(),
          description: descCtrl.text.trim(),
          kind: kind,
          folderId: folderId,
        );
        if (created != null && mounted) {
          setState(() {
            _bucketKind = _CodexBucketKind.sharedGroup;
            _selectedId = created.id;
            _editingPersonaId = null;
            _subTab = CodexSubTab.lore;
          });
        }
      } else {
        widget.actions.onCreateLorebookGroup?.call(
          name: nameCtrl.text.trim(),
          description: descCtrl.text.trim(),
        );
      }
    }
    nameCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _openEditGroupDialog(TextLorebookGroup group) async {
    final c = context.ui;
    final l = context.l10n;
    final nameCtrl = TextEditingController(text: group.name);
    final descCtrl = TextEditingController(text: group.description);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: c.raised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.border),
        ),
        child: SizedBox(
          width: 440,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(
                  group.isFullProject ? '编辑完整设定项目' : '编辑轻量世界书',
                  style: UiText.sans(
                    15,
                    weight: FontWeight.w600,
                    color: c.ink,
                  ),
                ),
                TextStudioInputField(
                  controller: nameCtrl,
                  autofocus: true,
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
      widget.actions.onUpdateLorebookGroup?.call(
        group.copyWith(
          name: nameCtrl.text.trim(),
          description: descCtrl.text.trim(),
        ),
      );
    }
    nameCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _openCreateOrRenameCodexFolderDialog({
    TextCodexFolder? existing,
  }) async {
    final c = context.ui;
    final l = context.l10n;
    final ctrl = TextEditingController(text: existing?.name ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: c.raised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.border),
        ),
        child: SizedBox(
          width: 360,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(
                  existing == null ? '新建设定库文件夹' : '重命名文件夹',
                  style: UiText.sans(14, weight: FontWeight.w600, color: c.ink),
                ),
                TextStudioInputField(
                  controller: ctrl,
                  hint: '例如：类脑散装世界书 / 怪谈企划',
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
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      if (existing == null) {
        widget.actions.onCreateCodexFolder?.call(ctrl.text.trim());
      } else {
        widget.actions.onUpdateCodexFolder?.call(
          existing.id,
          name: ctrl.text.trim(),
        );
      }
    }
    ctrl.dispose();
  }

  Future<void> _openMoveTargetDialog({
    required List<String> entryIds,
    required String title,
  }) async {
    if (entryIds.isEmpty) return;
    final c = context.ui;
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
                        if (widget.data.lorebookGroups.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
                            child: Text(
                              '世界与设定包',
                              style: UiText.sans(11, color: c.faint),
                            ),
                          ),
                          for (final g in widget.data.lorebookGroups)
                            _MoveOptionRow(
                              label: g.name,
                              leading: TextCodexIcon(
                                g.isLightweightLorebook
                                    ? TextCodexIconKind.lightLorebook
                                    : TextCodexIconKind.worldProject,
                                size: 15,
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
                            label: '通用素材库',
                            leading: TextCodexIcon.generalPool(
                              size: 15,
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
    final effectiveCategories = _effectiveCategoriesForCurrentBucket(
      bucketEntries,
    );
    final hasUncategorized = bucketEntries.any((e) => e.category.isEmpty);
    final isOfficialSelectedStory = selectedStory?.isOfficialEngine == true;
    final activeCategoryFilter =
        _categoryFilter == null ||
            _categoryFilter!.isEmpty ||
            effectiveCategories.contains(_categoryFilter)
        ? _categoryFilter
        : null;
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = bucketEntries.where((e) {
      if (activeCategoryFilter != null && e.category != activeCategoryFilter) {
        return false;
      }
      if (_triggerFilter != null && e.triggerMode != _triggerFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return e.name.toLowerCase().contains(q) ||
          e.content.toLowerCase().contains(q) ||
          e.keys.any((k) => k.toLowerCase().contains(q)) ||
          e.secondaryKeys.any((k) => k.toLowerCase().contains(q));
    }).toList();

    final activeEval =
        widget.data.thirdPartyContextStats?.loreEvaluation ??
        widget.data.contextAssembly?.loreEvaluation;
    final triggeredIds = {
      if (activeEval != null)
        for (final item in activeEval.active) item.entry.id
      else ...[
        for (final e
            in widget.data.contextAssembly?.triggeredLorebooks ??
                const <TextLorebookEntry>[])
          e.id,
        for (final e
            in widget.data.thirdPartyContextStats?.triggeredLorebooks ??
                const <TextLorebookEntry>[])
          e.id,
      ],
    };
    final unassignedEntries = _entriesForBucket(
      _CodexBucketKind.unassigned,
      null,
    );

    final activeTitle = switch (_bucketKind) {
      _CodexBucketKind.personas => '角色与实体库',
      _CodexBucketKind.story =>
        selectedStory?.title ?? l.textStudio_loreLibraryTitle,
      _CodexBucketKind.sharedGroup =>
        selectedGroup?.name ?? l.textStudio_codexSharedSection,
      _CodexBucketKind.unassigned => '通用素材库',
    };

    final CodexSubTab effectiveSubTab = switch (_bucketKind) {
      _CodexBucketKind.personas => CodexSubTab.lore,
      _CodexBucketKind.story when isOfficialSelectedStory => CodexSubTab.lore,
      _CodexBucketKind.sharedGroup
          when selectedGroup?.isLightweightLorebook == true =>
        CodexSubTab.lore,
      _CodexBucketKind.unassigned =>
        _subTab == CodexSubTab.characters ? CodexSubTab.audio : _subTab,
      _ => _subTab,
    };

    final allCustomAudioForMiniBar = <TextCustomAudioEntry>[
      for (final s in widget.data.stories) ...s.customAudioEntries,
      for (final g in widget.data.lorebookGroups) ...g.customAudioEntries,
      ...widget.data.generalAssets.baseAudioEntries,
      ...widget.data.generalAssets.customAudioEntries,
    ];

    final storyEffectiveBackdrops =
        selectedStory == null || isOfficialSelectedStory
        ? const <TextStageBackdropAsset>[]
        : selectedStory.resolveEffectiveBackdrops(
            lorebookGroups: widget.data.lorebookGroups,
            generalAssets: widget.data.generalAssets,
          );
    final storyEffectiveAudio = selectedStory == null || isOfficialSelectedStory
        ? const <TextCustomAudioEntry>[]
        : selectedStory.resolveEffectiveAudioEntries(
            lorebookGroups: widget.data.lorebookGroups,
            generalAssets: widget.data.generalAssets,
          );
    final storyEffectiveCastCount =
        selectedStory == null || isOfficialSelectedStory
        ? 0
        : (selectedStory.personaId != null &&
                      selectedStory.personaId!.isNotEmpty
                  ? 1
                  : 0) +
              selectedStory
                  .resolveMountedCast(
                    widget.data.personas,
                    lorebookGroups: widget.data.lorebookGroups,
                  )
                  .length;

    return ColoredBox(
      key: const Key('text-studio-lorebook-page'),
      color: c.page,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 左侧分组栏（角色与实体库 + 通用素材库 + 世界与设定包）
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
                              '${widget.data.lorebookGroups.length} 包',
                              style: UiText.mono(10.5, color: c.muted),
                            ),
                          ),
                          const Spacer(),
                          if (widget.actions.onReloadFromDisk != null)
                            Tooltip(
                              message: '从磁盘刷新故事与素材',
                              child: InkWell(
                                key: const Key('codex-reload-disk-btn'),
                                onTap: widget.actions.onReloadFromDisk,
                                borderRadius: BorderRadius.circular(5),
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(
                                    Icons.refresh_rounded,
                                    size: 14.5,
                                    color: c.muted,
                                  ),
                                ),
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
                        padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
                        child: Text(
                          '全局资产库',
                          style: UiText.sans(
                            11,
                            weight: FontWeight.w600,
                            color: c.faint,
                          ),
                        ),
                      ),
                      _CodexSidebarItem(
                        key: const Key('codex-group-personas'),
                        selected: _bucketKind == _CodexBucketKind.personas,
                        title: '角色与实体库',
                        subtitle: '跨故事主角 · 参演 · 立绘差分',
                        count: widget.data.personas.length,
                        leading: TextCodexIcon.personas(
                          size: 16,
                          color: _bucketKind == _CodexBucketKind.personas
                              ? c.ink
                              : c.muted,
                        ),
                        onTap: () => setState(() {
                          _bucketKind = _CodexBucketKind.personas;
                          _selectedId = null;
                          _editingPersonaId = null;
                        }),
                      ),
                      _CodexSidebarItem(
                        key: const Key('codex-group-unassigned'),
                        selected: _bucketKind == _CodexBucketKind.unassigned,
                        title: '通用素材库',
                        subtitle: '基础声库 · 通用背景与词条',
                        count:
                            widget.data.generalAssets.totalCount +
                            widget.data.generalAssets.visibleBuiltinCount +
                            widget.data.generalAssets.baseAudioEntries.length +
                            unassignedEntries.length,
                        leading: TextCodexIcon.generalPool(
                          size: 16,
                          color: _bucketKind == _CodexBucketKind.unassigned
                              ? c.ink
                              : c.muted,
                        ),
                        onTap: () => setState(() {
                          final wasUnassigned =
                              _bucketKind == _CodexBucketKind.unassigned;
                          _bucketKind = _CodexBucketKind.unassigned;
                          _selectedId = null;
                          _editingPersonaId = null;
                          if (!wasUnassigned) {
                            _subTab = CodexSubTab.audio;
                          }
                        }),
                      ),
                      const SizedBox(height: 14),
                      // #10 + #11 + #12 独立「世界与设定包」区（彻底脱离会话，支持文件夹收纳、拖拽排序与两级创建）
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 2, 4, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '世界与设定包',
                                style: UiText.sans(
                                  11,
                                  weight: FontWeight.w600,
                                  color: c.faint,
                                ),
                              ),
                            ),
                            if (widget.actions.onCreateCodexPack != null ||
                                widget.actions.onCreateLorebookGroup != null)
                              PopupMenuButton<String>(
                                key: const Key('codex-new-shared-group'),
                                tooltip: '新建世界书 / 完整设定项目 / 文件夹',
                                color: c.raised,
                                onSelected: (action) {
                                  switch (action) {
                                    case 'lorebook':
                                      _openCreatePackDialog(
                                        initialKind: TextCodexPackKind.lorebook,
                                      );
                                    case 'project':
                                      _openCreatePackDialog(
                                        initialKind: TextCodexPackKind.project,
                                      );
                                    case 'import':
                                      widget.actions.onImportLorebookAsNewPack
                                          ?.call();
                                    case 'folder':
                                      _openCreateOrRenameCodexFolderDialog();
                                  }
                                },
                                itemBuilder: (_) => [
                                  PopupMenuItem<String>(
                                    value: 'lorebook',
                                    child: Row(
                                      spacing: 8,
                                      children: [
                                        TextCodexIcon.lightLorebook(
                                          size: 16,
                                          color: c.ink,
                                        ),
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '新建轻量世界书',
                                              style: UiText.sans(
                                                12,
                                                weight: FontWeight.w600,
                                                color: c.ink,
                                              ),
                                            ),
                                            Text(
                                              '纯词条包，无空媒体模块',
                                              style: UiText.sans(
                                                10.5,
                                                color: c.faint,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  PopupMenuItem<String>(
                                    value: 'project',
                                    child: Row(
                                      spacing: 8,
                                      children: [
                                        TextCodexIcon.worldProject(
                                          size: 16,
                                          color: c.accent,
                                        ),
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '新建完整设定项目',
                                              style: UiText.sans(
                                                12,
                                                weight: FontWeight.w600,
                                                color: c.ink,
                                              ),
                                            ),
                                            Text(
                                              '世界书 + 场景 + 音频 + 角色',
                                              style: UiText.sans(
                                                10.5,
                                                color: c.faint,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (widget
                                          .actions
                                          .onImportLorebookAsNewPack !=
                                      null) ...[
                                    const PopupMenuDivider(),
                                    PopupMenuItem<String>(
                                      value: 'import',
                                      child: Row(
                                        spacing: 8,
                                        children: [
                                          Icon(
                                            Icons.file_download_outlined,
                                            size: 15,
                                            color: c.muted,
                                          ),
                                          Text(
                                            '导入世界书 (.lorebook / .json)',
                                            style: UiText.sans(
                                              12,
                                              color: c.ink,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  if (widget.actions.onCreateCodexFolder !=
                                      null)
                                    PopupMenuItem<String>(
                                      value: 'folder',
                                      child: Row(
                                        spacing: 8,
                                        children: [
                                          TextCodexIcon.folder(
                                            size: 15.5,
                                            color: c.muted,
                                          ),
                                          Text(
                                            '新建文件夹',
                                            style: UiText.sans(
                                              12,
                                              color: c.ink,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                                child: Padding(
                                  padding: const EdgeInsets.all(3),
                                  child: Icon(
                                    Icons.add_rounded,
                                    size: 15.5,
                                    color: c.accent,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      ..._buildCodexFoldersAndPacksTree(context),
                    ],
                  ),
                ),
                CodexMiniAudioBar(
                  soundscape: widget.data.soundscape,
                  allCustomEntries: allCustomAudioForMiniBar,
                  builtinOverrides:
                      widget.data.generalAssets.builtinSoundOverrides,
                  onStopAll:
                      widget.actions.onStopSoundscapePreview ??
                      widget.actions.onSoundscapeFadeAll,
                ),
                if (widget.data.activeStory != null &&
                    widget.data.activeStory!.isThirdPartyEngine)
                  _buildActiveStoryCastFooter(context),
              ],
            ),
          ),

          // 右侧分组详情 / 角色装配台 + 词条网格
          Expanded(
            child: Column(
              children: [
                WindowHeaderDragSurface(
                  child: SizedBox(height: topDragHeight, width: double.infinity),
                ),
                Expanded(
                  child:
                      (_bucketKind == _CodexBucketKind.personas &&
                          _editingPersonaId != null)
                      ? TextStudioCharacterWorkbench(
                          persona: widget.data.personas.firstWhere(
                            (p) => p.id == _editingPersonaId,
                          ),
                          activeStory: widget.data.activeStory,
                          actions: widget.actions,
                          imageResolver: widget.data.visualImageResolver,
                          onBack: () =>
                              setState(() => _editingPersonaId = null),
                        )
                      : LayoutBuilder(
                    builder: (context, constraints) {
                      final twoCol = constraints.maxWidth >= 740;
                      final personaTwoCol = constraints.maxWidth >= 820;
                      return SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 14, 24, 36),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1024),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 16,
                              children: [
                                // 顶部两行结构（#7）：首行标题 + 按钮组，次行简介占满全宽多行舒展展示
                                WindowHeaderDragSurface(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    spacing: 8,
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          Expanded(
                                            child: Row(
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
                                                if (_bucketKind ==
                                                    _CodexBucketKind.personas)
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 7,
                                                          vertical: 2,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: c.control,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            5,
                                                          ),
                                                      border: Border.all(
                                                        color: c.border,
                                                      ),
                                                    ),
                                                    child: Text(
                                                      '跨故事复用 · 零拷贝立绘',
                                                      style: UiText.mono(
                                                        10,
                                                        color: c.muted,
                                                      ),
                                                    ),
                                                  )
                                                else if (selectedStory != null)
                                                  _CodexFrameworkBadges(
                                                    engines: [
                                                      selectedStory.engine,
                                                    ],
                                                  )
                                                else if (selectedGroup != null) ...[
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 7,
                                                          vertical: 2,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color:
                                                          selectedGroup
                                                              .isFullProject
                                                          ? c.accent.withValues(
                                                              alpha: 0.13,
                                                            )
                                                          : c.control,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            5,
                                                          ),
                                                      border: Border.all(
                                                        color:
                                                            selectedGroup
                                                                .isFullProject
                                                            ? c.accent
                                                                  .withValues(
                                                                    alpha: 0.36,
                                                                  )
                                                            : c.border,
                                                      ),
                                                    ),
                                                    child: Text(
                                                      selectedGroup
                                                              .isFullProject
                                                          ? '完整设定项目'
                                                          : '轻量世界书',
                                                      style: UiText.sans(
                                                        10.5,
                                                        weight: FontWeight.w600,
                                                        color:
                                                            selectedGroup
                                                                .isFullProject
                                                            ? c.accent
                                                            : c.muted,
                                                      ),
                                                    ),
                                                  ),
                                                  const _CodexFrameworkBadges(
                                                    engines: [
                                                      TextStoryEngine
                                                          .officialNai,
                                                      TextStoryEngine
                                                          .thirdParty,
                                                    ],
                                                  ),
                                                  if (widget.actions
                                                          .onUpdateLorebookGroup !=
                                                      null)
                                                    Tooltip(
                                                      message: '编辑设定包名称与简介',
                                                      child: InkWell(
                                                        key: const Key(
                                                          'codex-edit-group-btn',
                                                        ),
                                                        onTap: () =>
                                                            _openEditGroupDialog(
                                                              selectedGroup,
                                                            ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              5,
                                                            ),
                                                        child: Padding(
                                                          padding:
                                                              const EdgeInsets.all(
                                                                4,
                                                              ),
                                                          child: Icon(
                                                            Icons.edit_outlined,
                                                            size: 14,
                                                            color: c.muted,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            spacing: 8,
                                            children: [
                                          if (_bucketKind ==
                                              _CodexBucketKind.personas) ...[
                                            if (widget.actions
                                                    .onImportPersonaBundle !=
                                                null)
                                              UiChipButton(
                                                key: const Key(
                                                  'codex-import-charpack',
                                                ),
                                                height: 30,
                                                onPressed: () async {
                                                  final imported = await widget
                                                      .actions
                                                      .onImportPersonaBundle!();
                                                  if (imported != null &&
                                                      mounted) {
                                                    setState(
                                                      () => _editingPersonaId =
                                                          imported.id,
                                                    );
                                                  }
                                                },
                                                children: const [
                                                  Text('导入角色包'),
                                                ],
                                              ),
                                            UiChipButton(
                                              key: const Key(
                                                'codex-add-persona',
                                              ),
                                              height: 30,
                                              primary: true,
                                              onPressed:
                                                  _createAndOpenCharacter,
                                              children: const [
                                                Icon(Icons.add, size: 14),
                                                Text('新建角色'),
                                              ],
                                            ),
                                          ] else ...[
                                            if (selectedGroup != null &&
                                                selectedGroup
                                                    .isLightweightLorebook &&
                                                widget.actions
                                                        .onUpgradeCodexPackToProject !=
                                                    null)
                                              UiChipButton(
                                                key: const Key(
                                                  'codex-upgrade-pack-btn',
                                                ),
                                                height: 30,
                                                onPressed: () => widget.actions
                                                    .onUpgradeCodexPackToProject!(
                                                  selectedGroup.id,
                                                ),
                                                children: const [
                                                  Icon(
                                                    Icons.upgrade_rounded,
                                                    size: 14,
                                                  ),
                                                  Text('升级为完整项目'),
                                                ],
                                              ),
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
                                            if (effectiveSubTab ==
                                                CodexSubTab.lore) ...[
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
                                                              _CodexBucketKind
                                                                  .story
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
                                                  Text(
                                                    l.textStudio_importLorebook,
                                                  ),
                                                ],
                                              ),
                                              if (widget.actions
                                                      .onExportWorldInfoScoped !=
                                                  null)
                                                PopupMenuButton<String>(
                                                  color: c.raised,
                                                  onSelected: (fmt) {
                                                    if (fmt == 'st') {
                                                      widget.actions
                                                          .onExportWorldInfoScoped!(
                                                        filePrefix: activeTitle,
                                                        entries: bucketEntries,
                                                      );
                                                    } else if (widget.actions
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
                                                  itemBuilder: (_) => [
                                                    PopupMenuItem<String>(
                                                      value: 'nai',
                                                      child: Text(
                                                        '导出 .lorebook（Studio / NAI）',
                                                        style: UiText.sans(
                                                          12,
                                                          color: c.ink,
                                                        ),
                                                      ),
                                                    ),
                                                    PopupMenuItem<String>(
                                                      value: 'st',
                                                      child: Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        spacing: 8,
                                                        children: [
                                                          UiSvgIcon.asset(
                                                            'assets/icons/sillytavern-icon.svg',
                                                            size: 14,
                                                            colorFilter:
                                                                ColorFilter.mode(
                                                                  c.muted,
                                                                  BlendMode
                                                                      .srcIn,
                                                                ),
                                                          ),
                                                          Text(
                                                            '导出 World Info .json（酒馆兼容）',
                                                            style: UiText.sans(
                                                              12,
                                                              color: c.ink,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                  child: Container(
                                                    height: 30,
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 10,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: c.control,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            6,
                                                          ),
                                                      border: Border.all(
                                                        color: c.border,
                                                      ),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      spacing: 4,
                                                      children: [
                                                        Text(
                                                          l.textStudio_exportLorebook,
                                                          style: UiText.sans(
                                                            12,
                                                            weight:
                                                                FontWeight.w500,
                                                            color: c.ink,
                                                          ),
                                                        ),
                                                        Icon(
                                                          Icons
                                                              .keyboard_arrow_down_rounded,
                                                          size: 14,
                                                          color: c.muted,
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                )
                                              else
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
                                                    Text(
                                                      l.textStudio_exportLorebook,
                                                    ),
                                                  ],
                                                ),
                                              UiChipButton(
                                                key: const Key('codex-add-entry'),
                                                height: 30,
                                                primary: true,
                                                onPressed: () =>
                                                    _openEntryEditor(),
                                                children: [
                                                  Text(
                                                    '+ ${l.textStudio_addEntry}',
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ],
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
                                      _CodexExpandableDescription(
                                        key: ValueKey(
                                          'codex-desc-${_bucketKind.name}-${_selectedId ?? "none"}',
                                        ),
                                        text: _bucketKind ==
                                                _CodexBucketKind.personas
                                            ? '统一管理可跨故事复用的主角档案、参演角色与实体立绘差分。'
                                            : (_bucketKind ==
                                                      _CodexBucketKind
                                                          .unassigned
                                                  ? '管理全局基础声库（默认暴露）与跨题材通用场景背景、自定义配乐与通用词条（按故事按需勾选启用）。'
                                                  : (selectedGroup != null &&
                                                            selectedGroup
                                                                .description
                                                                .isNotEmpty
                                                        ? selectedGroup
                                                              .description
                                                        : (selectedGroup
                                                                      ?.isLightweightLorebook ==
                                                                  true
                                                              ? '轻量纯词条世界书，可挂载至任意故事会话；随时可在右上角无损升级为完整设定项目。'
                                                              : '独立完整设定项目，包含世界书词条、16:9 场景背景、配乐音效与常驻角色；与故事会话彻底解耦。'))),
                                      ),
                                    ],
                                  ),
                                ),

                                if (_bucketKind == _CodexBucketKind.personas)
                                  _buildPersonaLibrarySection(
                                    context,
                                    personaTwoCol,
                                    availableWidth:
                                        (constraints.maxWidth - 48.0).clamp(
                                          260.0,
                                          1024.0,
                                        ),
                                  )
                                else ...[
                                  // 第三方故事顶部「素材继承」条（严格排除官方 NAI 故事）
                                  if (selectedStory != null &&
                                      !isOfficialSelectedStory)
                                    CodexStoryInheritanceStrip(
                                      story: selectedStory,
                                      lorebookGroups:
                                          widget.data.lorebookGroups,
                                      generalAssets: widget.data.generalAssets,
                                      effectiveBackdropsCount:
                                          storyEffectiveBackdrops.length,
                                      effectiveAudioCount:
                                          storyEffectiveAudio.length,
                                      effectiveCastCount:
                                          storyEffectiveCastCount,
                                      onToggleGroup: widget
                                                  .actions
                                                  .onToggleStoryLoreGroup ==
                                              null
                                          ? null
                                          : (gid) => widget
                                                .actions
                                                .onToggleStoryLoreGroup!(
                                                selectedStory.id,
                                                gid,
                                              ),
                                      onToggleGeneralAssets: widget
                                                  .actions
                                                  .onToggleStoryUseGeneralAssets ==
                                              null
                                          ? null
                                          : () => widget
                                                .actions
                                                .onToggleStoryUseGeneralAssets!(
                                                selectedStory.id,
                                              ),
                                    ),

                                  // 设定集 3.1 子标签栏：轻量世界书隐藏多余空模块，完整设定项目与通用素材库展示对应标签
                                  if (!(_bucketKind == _CodexBucketKind.story &&
                                          isOfficialSelectedStory) &&
                                      !(selectedGroup?.isLightweightLorebook ==
                                          true))
                                    CodexSubTabBar(
                                      activeTab: effectiveSubTab,
                                      onSelect: (tab) =>
                                          setState(() => _subTab = tab),
                                      tabs: switch (_bucketKind) {
                                        _CodexBucketKind.unassigned => [
                                          (
                                            tab: CodexSubTab.backdrops,
                                            label: '场景背景',
                                            count: widget
                                                .data
                                                .generalAssets
                                                .stageBackdrops
                                                .length,
                                          ),
                                          (
                                            tab: CodexSubTab.audio,
                                            label: '音乐与音频',
                                            count:
                                                widget
                                                    .data
                                                    .generalAssets
                                                    .visibleBuiltinCount +
                                                widget
                                                    .data
                                                    .generalAssets
                                                    .baseAudioEntries
                                                    .length +
                                                widget
                                                    .data
                                                    .generalAssets
                                                    .customAudioEntries
                                                    .length,
                                          ),
                                          (
                                            tab: CodexSubTab.lore,
                                            label: '通用词条',
                                            count: unassignedEntries.length,
                                          ),
                                        ],
                                        _CodexBucketKind.sharedGroup => [
                                          (
                                            tab: CodexSubTab.lore,
                                            label: '世界书',
                                            count: bucketEntries.length,
                                          ),
                                          (
                                            tab: CodexSubTab.backdrops,
                                            label: '场景背景',
                                            count:
                                                selectedGroup
                                                    ?.stageBackdrops
                                                    .length ??
                                                0,
                                          ),
                                          (
                                            tab: CodexSubTab.audio,
                                            label: '音乐与音频',
                                            count:
                                                selectedGroup
                                                    ?.customAudioEntries
                                                    .length ??
                                                0,
                                          ),
                                          (
                                            tab: CodexSubTab.characters,
                                            label: '关联角色',
                                            count:
                                                selectedGroup
                                                    ?.linkedPersonaIds
                                                    .length ??
                                                0,
                                          ),
                                        ],
                                        _ => [
                                          (
                                            tab: CodexSubTab.lore,
                                            label: '世界书',
                                            count: bucketEntries.length,
                                          ),
                                          (
                                            tab: CodexSubTab.backdrops,
                                            label: '场景背景',
                                            count:
                                                storyEffectiveBackdrops.length,
                                          ),
                                          (
                                            tab: CodexSubTab.audio,
                                            label: '音乐与音频',
                                            count: storyEffectiveAudio.length,
                                          ),
                                          (
                                            tab: CodexSubTab.characters,
                                            label: '关联角色',
                                            count: storyEffectiveCastCount,
                                          ),
                                        ],
                                      },
                                    ),

                                  if (effectiveSubTab == CodexSubTab.backdrops)
                                    _buildScopedBackdropsView(
                                      context,
                                      selectedStory: selectedStory,
                                      selectedGroup: selectedGroup,
                                      twoCol: twoCol,
                                    )
                                  else if (effectiveSubTab == CodexSubTab.audio)
                                    _buildScopedAudioView(
                                      context,
                                      selectedStory: selectedStory,
                                      selectedGroup: selectedGroup,
                                    )
                                  else if (effectiveSubTab ==
                                      CodexSubTab.characters)
                                    CodexLinkedCharactersView(
                                      personas: widget.data.personas,
                                      story: selectedStory,
                                      group: selectedGroup,
                                      lorebookGroups:
                                          widget.data.lorebookGroups,
                                      imageResolver:
                                          widget.data.visualImageResolver,
                                      onToggleStoryMount:
                                          selectedStory == null ||
                                              widget.actions
                                                      .onToggleStoryMountedPersona ==
                                                  null
                                          ? null
                                          : (pid) => widget
                                                .actions
                                                .onToggleStoryMountedPersona!(
                                                selectedStory.id,
                                                pid,
                                              ),
                                      onToggleGroupPersona:
                                          selectedGroup == null ||
                                              widget.actions
                                                      .onToggleWorldGroupPersona ==
                                                  null
                                          ? null
                                          : (pid) => widget
                                                .actions
                                                .onToggleWorldGroupPersona!(
                                                selectedGroup.id,
                                                pid,
                                              ),
                                      onOpenPersonaLibrary: (pid) => setState(
                                        () {
                                          _bucketKind =
                                              _CodexBucketKind.personas;
                                          _selectedId = null;
                                          _editingPersonaId = pid;
                                        },
                                      ),
                                    )
                                  else ...[
                                  // 选中故事时：可折叠「故事设定档案」
                                  if (selectedStory != null)
                                    _buildStoryDossier(context, selectedStory),

                                  // 组内词条搜索框 + 分类/触发筛选条
                                  Row(
                                    spacing: 10,
                                    children: [
                                      Expanded(
                                        child: TextStudioInputField(
                                          controller: _searchCtrl,
                                          hint: l.textStudio_loreSearch,
                                          onChanged: (_) => setState(() {}),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      _CodexFilterChip(
                                        label: '全部分类',
                                        selected: activeCategoryFilter == null,
                                        onTap: () => setState(
                                          () => _categoryFilter = null,
                                        ),
                                      ),
                                      for (final cat in effectiveCategories)
                                        _CodexFilterChip(
                                          label: cat,
                                          selected: activeCategoryFilter == cat,
                                          onTap: () => setState(
                                            () => _categoryFilter =
                                                activeCategoryFilter == cat
                                                ? null
                                                : cat,
                                          ),
                                        ),
                                      if (hasUncategorized ||
                                          activeCategoryFilter == '')
                                        _CodexFilterChip(
                                          label: '未分类',
                                          selected: activeCategoryFilter == '',
                                          onTap: () => setState(
                                            () => _categoryFilter =
                                                activeCategoryFilter == ''
                                                ? null
                                                : '',
                                          ),
                                        ),
                                      if ((_bucketKind ==
                                                  _CodexBucketKind.story ||
                                              _bucketKind ==
                                                  _CodexBucketKind
                                                      .sharedGroup ||
                                              _bucketKind ==
                                                  _CodexBucketKind
                                                      .unassigned) &&
                                          widget.actions
                                                  .onUpdateLorebookCategories !=
                                              null)
                                        _CodexFilterChip(
                                          key: const Key(
                                            'codex-manage-categories-btn',
                                          ),
                                          label: '+ 管理分类',
                                          selected: false,
                                          onTap: () =>
                                              _openManageCategoriesDialog(
                                                scopeTitle: activeTitle,
                                                categories: effectiveCategories,
                                                bucketEntries: bucketEntries,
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
                                              ),
                                        ),
                                      Container(
                                        width: 1,
                                        height: 14,
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 2,
                                        ),
                                        color: c.border,
                                      ),
                                      for (final mode
                                          in isOfficialSelectedStory
                                              ? const [
                                                  LorebookTriggerMode.keyword,
                                                  LorebookTriggerMode.constant,
                                                ]
                                              : LorebookTriggerMode.values)
                                        _CodexFilterChip(
                                          label: lorebookTriggerModeLabel(mode),
                                          selected: _triggerFilter == mode,
                                          accent: true,
                                          onTap: () => setState(
                                            () => _triggerFilter =
                                                _triggerFilter == mode
                                                ? null
                                                : mode,
                                          ),
                                        ),
                                    ],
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
                                        bucketEntries.isEmpty
                                            ? l.textStudio_codexEmptyGroup
                                            : '当前筛选条件下无匹配词条',
                                        textAlign: TextAlign.center,
                                        style: UiText.sans(
                                          12.5,
                                          color: c.faint,
                                        ),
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
                                                      hitItem: activeEval
                                                          ?.activeFor(
                                                            filtered[i].id,
                                                          ),
                                                      skippedItem: activeEval
                                                          ?.skippedFor(
                                                            filtered[i].id,
                                                          ),
                                                      isOfficialNai:
                                                          isOfficialSelectedStory,
                                                    ),
                                                  ),
                                                  if (i + 1 < filtered.length)
                                                    Expanded(
                                                      child: _buildEntryCard(
                                                        context,
                                                        filtered[i + 1],
                                                        triggeredIds.contains(
                                                              filtered[i + 1]
                                                                  .id,
                                                            ) &&
                                                            filtered[i + 1]
                                                                .enabled,
                                                        hitItem: activeEval
                                                            ?.activeFor(
                                                              filtered[i + 1]
                                                                  .id,
                                                            ),
                                                        skippedItem: activeEval
                                                            ?.skippedFor(
                                                              filtered[i + 1]
                                                                  .id,
                                                            ),
                                                        isOfficialNai:
                                                            isOfficialSelectedStory,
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
                                            hitItem: activeEval?.activeFor(e.id),
                                            skippedItem: activeEval?.skippedFor(
                                              e.id,
                                            ),
                                            isOfficialNai:
                                                isOfficialSelectedStory,
                                          ),
                                      ],
                                    ),
                                  ],
                                ],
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

  Widget _buildScopedBackdropsView(
    BuildContext context, {
    required TextStory? selectedStory,
    required TextLorebookGroup? selectedGroup,
    required bool twoCol,
  }) {
    final items =
        <
          ({
            TextStageBackdropAsset asset,
            String sourceLabel,
            bool isInherited,
            bool isLocalOverride,
          })
        >[];
    if (_bucketKind == _CodexBucketKind.story && selectedStory != null) {
      final inheritedIds = <String>{};
      final groupById = {for (final g in widget.data.lorebookGroups) g.id: g};
      for (final gid in selectedStory.attachedLoreGroupIds) {
        final g = groupById[gid];
        if (g == null) continue;
        for (final b in g.stageBackdrops) {
          inheritedIds.add(b.id.toLowerCase());
        }
      }
      if (selectedStory.useGeneralAssets) {
        for (final b in widget.data.generalAssets.stageBackdrops) {
          inheritedIds.add(b.id.toLowerCase());
        }
      }
      final seen = <String>{};
      for (final local in selectedStory.stageBackdrops) {
        final k = local.id.toLowerCase();
        if (!seen.add(k)) continue;
        final overrides = inheritedIds.contains(k);
        items.add((
          asset: local,
          sourceLabel: overrides ? '本故事覆盖' : '本故事',
          isInherited: false,
          isLocalOverride: overrides,
        ));
      }
      for (final gid in selectedStory.attachedLoreGroupIds) {
        final g = groupById[gid];
        if (g == null) continue;
        for (final b in g.stageBackdrops) {
          final k = b.id.toLowerCase();
          if (!seen.add(k)) continue;
          final normalized = TextWorldAssetRef.isScopedRef(b.fileName)
              ? b
              : b.copyWith(
                  fileName: TextWorldAssetRef.worldRef(g.id, b.fileName),
                );
          items.add((
            asset: normalized,
            sourceLabel: '世界观 · ${g.name}',
            isInherited: true,
            isLocalOverride: false,
          ));
        }
      }
      if (selectedStory.useGeneralAssets) {
        for (final b in widget.data.generalAssets.stageBackdrops) {
          final k = b.id.toLowerCase();
          if (!seen.add(k)) continue;
          final normalized = TextWorldAssetRef.isScopedRef(b.fileName)
              ? b
              : b.copyWith(fileName: TextWorldAssetRef.generalRef(b.fileName));
          items.add((
            asset: normalized,
            sourceLabel: '通用素材库',
            isInherited: true,
            isLocalOverride: false,
          ));
        }
      }
      return CodexBackdropsGalleryView(
        scopeLabel: selectedStory.title,
        storyIdForResolver: selectedStory.id,
        isStoryScope: true,
        defaultBackdropId: selectedStory.defaultBackdropId,
        items: items,
        twoCol: twoCol,
        imageResolver: widget.data.visualImageResolver,
        onImportBackdrop: widget.actions.onImportScopedBackdrop == null
            ? null
            : () => widget.actions.onImportScopedBackdrop!(
                storyId: selectedStory.id,
              ),
        onEditBackdrop: widget.actions.onUpdateScopedBackdrop == null
            ? null
            : (b) => widget.actions.onUpdateScopedBackdrop!(
                b,
                storyId: selectedStory.id,
              ),
        onDeleteBackdrop: widget.actions.onDeleteScopedBackdrop == null
            ? null
            : (b) => widget.actions.onDeleteScopedBackdrop!(
                b.id,
                storyId: selectedStory.id,
              ),
        onSetDefaultBackdrop: widget.actions.onSetStoryDefaultBackdrop == null
            ? null
            : (bgId) => widget.actions.onSetStoryDefaultBackdrop!(
                selectedStory.id,
                bgId,
              ),
        onOverrideInheritedBackdrop:
            widget.actions.onImportScopedBackdrop == null
            ? null
            : (bg) => widget.actions.onImportScopedBackdrop!(
                storyId: selectedStory.id,
                overrideId: bg.id,
                name: bg.name,
                note: bg.note,
              ),
      );
    }
    if (_bucketKind == _CodexBucketKind.sharedGroup && selectedGroup != null) {
      for (final b in selectedGroup.stageBackdrops) {
        final normalized = TextWorldAssetRef.isScopedRef(b.fileName)
            ? b
            : b.copyWith(
                fileName: TextWorldAssetRef.worldRef(
                  selectedGroup.id,
                  b.fileName,
                ),
              );
        items.add((
          asset: normalized,
          sourceLabel: '世界观 · ${selectedGroup.name}',
          isInherited: false,
          isLocalOverride: false,
        ));
      }
      return CodexBackdropsGalleryView(
        scopeLabel: selectedGroup.name,
        storyIdForResolver: '',
        isStoryScope: false,
        defaultBackdropId: selectedGroup.defaultBackdropId,
        items: items,
        twoCol: twoCol,
        imageResolver: widget.data.visualImageResolver,
        onSetDefaultBackdrop:
            widget.actions.onSetWorldGroupDefaultBackdrop == null
            ? null
            : (bgId) => widget.actions.onSetWorldGroupDefaultBackdrop!(
                selectedGroup.id,
                selectedGroup.defaultBackdropId == bgId ? null : bgId,
              ),
        onImportBackdrop: widget.actions.onImportScopedBackdrop == null
            ? null
            : () => widget.actions.onImportScopedBackdrop!(
                groupId: selectedGroup.id,
              ),
        onEditBackdrop: widget.actions.onUpdateScopedBackdrop == null
            ? null
            : (b) => widget.actions.onUpdateScopedBackdrop!(
                b,
                groupId: selectedGroup.id,
              ),
        onDeleteBackdrop: widget.actions.onDeleteScopedBackdrop == null
            ? null
            : (b) => widget.actions.onDeleteScopedBackdrop!(
                b.id,
                groupId: selectedGroup.id,
              ),
      );
    }
    for (final b in widget.data.generalAssets.stageBackdrops) {
      final normalized = TextWorldAssetRef.isScopedRef(b.fileName)
          ? b
          : b.copyWith(fileName: TextWorldAssetRef.generalRef(b.fileName));
      items.add((
        asset: normalized,
        sourceLabel: '通用素材库',
        isInherited: false,
        isLocalOverride: false,
      ));
    }
    return CodexBackdropsGalleryView(
      scopeLabel: '通用素材库',
      storyIdForResolver: '',
      isStoryScope: false,
      defaultBackdropId: null,
      items: items,
      twoCol: twoCol,
      imageResolver: widget.data.visualImageResolver,
      onImportBackdrop: widget.actions.onImportScopedBackdrop == null
          ? null
          : () => widget.actions.onImportScopedBackdrop!(isGeneral: true),
      onEditBackdrop: widget.actions.onUpdateScopedBackdrop == null
          ? null
          : (b) => widget.actions.onUpdateScopedBackdrop!(b, isGeneral: true),
      onDeleteBackdrop: widget.actions.onDeleteScopedBackdrop == null
          ? null
          : (b) =>
                widget.actions.onDeleteScopedBackdrop!(b.id, isGeneral: true),
    );
  }

  List<Widget> _buildCodexFoldersAndPacksTree(BuildContext context) {
    final c = context.ui;
    final folders = [...widget.data.codexFolders]
      ..sort((a, b) {
        final cmp = a.order.compareTo(b.order);
        return cmp != 0 ? cmp : a.createdAt.compareTo(b.createdAt);
      });
    final validFolderIds = {for (final f in folders) f.id};
    final groups = [...widget.data.lorebookGroups]
      ..sort((a, b) {
        final cmp = a.order.compareTo(b.order);
        return cmp != 0 ? cmp : a.createdAt.compareTo(b.createdAt);
      });

    final out = <Widget>[];
    for (final folder in folders) {
      final children = groups
          .where((g) => g.folderId == folder.id)
          .toList(growable: false);
      final folderRow = DragTarget<String>(
        onWillAcceptWithDetails: (details) {
          final data = details.data;
          if (data.startsWith('pack:')) return true;
          if (data.startsWith('folder:') && data != 'folder:${folder.id}') {
            return true;
          }
          return false;
        },
        onAcceptWithDetails: (details) {
          final data = details.data;
          if (data.startsWith('pack:')) {
            final packId = data.substring(5);
            widget.actions.onMoveCodexPackToFolder?.call(packId, folder.id);
            if (folder.collapsed) {
              widget.actions.onUpdateCodexFolder?.call(
                folder.id,
                collapsed: false,
              );
            }
          } else if (data.startsWith('folder:')) {
            final draggedFolderId = data.substring(7);
            _handleFolderDropOnFolder(draggedFolderId, folder.id);
          }
        },
        builder: (ctx, candidates, _) {
          final isDropTarget = candidates.isNotEmpty;
          return Draggable<String>(
            data: 'folder:${folder.id}',
            dragAnchorStrategy: pointerDragAnchorStrategy,
            onDragStarted: () => setState(() => _draggingFolderId = folder.id),
            onDragEnd: (_) => setState(() => _draggingFolderId = null),
            feedback: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: c.raised,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: c.accent),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    TextCodexIcon.folder(size: 15, color: c.accent),
                    Text(
                      folder.name,
                      style: UiText.sans(
                        12,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            child: Opacity(
              opacity: _draggingFolderId == folder.id ? 0.35 : 1.0,
              child: _CodexFolderHeader(
                key: Key('codex-folder-${folder.id}'),
                folder: folder,
                childCount: children.length,
                highlighted: isDropTarget,
                onToggle: () => widget.actions.onUpdateCodexFolder?.call(
                  folder.id,
                  collapsed: !folder.collapsed,
                ),
                onRename: () =>
                    _openCreateOrRenameCodexFolderDialog(existing: folder),
                onDelete: () =>
                    widget.actions.onDeleteCodexFolder?.call(folder.id),
              ),
            ),
          );
        },
      );
      out.add(folderRow);
      if (!folder.collapsed) {
        out.add(
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 4),
            child: Container(
              padding: const EdgeInsets.only(left: 7),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: c.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (children.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      child: Text(
                        '拖入设定包到此文件夹',
                        style: UiText.sans(10.5, color: c.faint),
                      ),
                    )
                  else
                    for (final g in children)
                      _buildDraggablePackItem(context, g),
                ],
              ),
            ),
          ),
        );
      }
    }

    // 顶层设定包（未归入任何文件夹）
    final rootPacks = groups
        .where((g) => g.folderId == null || !validFolderIds.contains(g.folderId))
        .toList(growable: false);
    for (final g in rootPacks) {
      out.add(_buildDraggablePackItem(context, g));
    }

    if (groups.isEmpty && folders.isEmpty) {
      out.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
          child: Text(
            '点击上方 + 创建轻量世界书、完整设定项目或文件夹',
            style: UiText.sans(11, color: c.faint, height: 1.45),
          ),
        ),
      );
    }

    // 拖拽设定包时提供移回顶层的投放区
    if (_draggingPackId != null) {
      out.add(
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: DragTarget<String>(
            onWillAcceptWithDetails: (d) => d.data.startsWith('pack:'),
            onAcceptWithDetails: (d) {
              final packId = d.data.substring(5);
              widget.actions.onMoveCodexPackToFolder?.call(packId, null);
            },
            builder: (ctx, cand, _) {
              final active = cand.isNotEmpty;
              return Container(
                key: const Key('codex-root-drop-zone'),
                padding: const EdgeInsets.symmetric(vertical: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: active
                      ? c.accent.withValues(alpha: 0.14)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: active ? c.accent : c.border,
                  ),
                ),
                child: Text(
                  '拖放到此处移出文件夹',
                  style: UiText.sans(
                    10.5,
                    color: active ? c.accent : c.faint,
                  ),
                ),
              );
            },
          ),
        ),
      );
    }
    return out;
  }

  Widget _buildDraggablePackItem(BuildContext context, TextLorebookGroup g) {
    final c = context.ui;
    final loreCount = _entriesForBucket(
      _CodexBucketKind.sharedGroup,
      g.id,
    ).length;
    final isLight = g.isLightweightLorebook;
    final subtitle = isLight
        ? '轻量世界书'
        : '${g.stageBackdrops.length} 景 · ${g.customAudioEntries.length} 音 · ${g.linkedPersonaIds.length} 角';
    final selected =
        _bucketKind == _CodexBucketKind.sharedGroup && _selectedId == g.id;
    final itemWidget = _CodexSidebarItem(
      key: Key('codex-group-shared-${g.id}'),
      selected: selected,
      title: g.name,
      subtitle: subtitle,
      count: loreCount,
      leading: TextCodexIcon(
        isLight
            ? TextCodexIconKind.lightLorebook
            : TextCodexIconKind.worldProject,
        size: 15.5,
        color: selected ? c.ink : c.muted,
      ),
      onDelete: widget.actions.onDeleteLorebookGroup != null
          ? () => widget.actions.onDeleteLorebookGroup!(g.id)
          : null,
      onTap: () => setState(() {
        _bucketKind = _CodexBucketKind.sharedGroup;
        _selectedId = g.id;
        _editingPersonaId = null;
        if (isLight) _subTab = CodexSubTab.lore;
      }),
    );

    return DragTarget<String>(
      onWillAcceptWithDetails: (details) =>
          details.data.startsWith('pack:') && details.data != 'pack:${g.id}',
      onAcceptWithDetails: (details) {
        final draggedPackId = details.data.substring(5);
        _handlePackDropOnPack(draggedPackId, g);
      },
      builder: (ctx, cand, _) {
        final hovered = cand.isNotEmpty;
        return Container(
          decoration: hovered
              ? BoxDecoration(
                  border: Border(
                    top: BorderSide(color: c.accent, width: 2),
                  ),
                )
              : null,
          child: Draggable<String>(
            data: 'pack:${g.id}',
            dragAnchorStrategy: pointerDragAnchorStrategy,
            onDragStarted: () => setState(() => _draggingPackId = g.id),
            onDragEnd: (_) => setState(() => _draggingPackId = null),
            feedback: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: c.raised,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: c.accent),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    TextCodexIcon(
                      isLight
                          ? TextCodexIconKind.lightLorebook
                          : TextCodexIconKind.worldProject,
                      size: 15,
                      color: c.accent,
                    ),
                    Text(
                      g.name,
                      style: UiText.sans(
                        12,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            child: Opacity(
              opacity: _draggingPackId == g.id ? 0.35 : 1.0,
              child: itemWidget,
            ),
          ),
        );
      },
    );
  }

  void _handlePackDropOnPack(String draggedPackId, TextLorebookGroup target) {
    final ordered = [...widget.data.lorebookGroups]
      ..sort((a, b) {
        final cmp = a.order.compareTo(b.order);
        return cmp != 0 ? cmp : a.createdAt.compareTo(b.createdAt);
      });
    final ids = ordered.map((e) => e.id).toList();
    if (!ids.remove(draggedPackId)) return;
    final targetIdx = ids.indexOf(target.id);
    if (targetIdx < 0) return;
    ids.insert(targetIdx, draggedPackId);
    widget.actions.onReorderCodexPacks?.call(
      ids,
      movedGroupId: draggedPackId,
      targetFolderId: target.folderId,
      updateMovedFolder: true,
    );
  }

  void _handleFolderDropOnFolder(String draggedFolderId, String targetFolderId) {
    final ordered = [...widget.data.codexFolders]
      ..sort((a, b) {
        final cmp = a.order.compareTo(b.order);
        return cmp != 0 ? cmp : a.createdAt.compareTo(b.createdAt);
      });
    final ids = ordered.map((e) => e.id).toList();
    if (!ids.remove(draggedFolderId)) return;
    final targetIdx = ids.indexOf(targetFolderId);
    if (targetIdx < 0) return;
    ids.insert(targetIdx, draggedFolderId);
    widget.actions.onReorderCodexFolders?.call(ids);
  }

  Widget _buildScopedAudioView(
    BuildContext context, {
    required TextStory? selectedStory,
    required TextLorebookGroup? selectedGroup,
  }) {
    final items =
        <
          ({
            TextCustomAudioEntry entry,
            String sourceLabel,
            bool isInherited,
          })
        >[];
    if (_bucketKind == _CodexBucketKind.story && selectedStory != null) {
      final seen = <String>{};
      for (final local in selectedStory.customAudioEntries) {
        if (!seen.add(local.id.toLowerCase())) continue;
        items.add((entry: local, sourceLabel: '本故事', isInherited: false));
      }
      final groupById = {for (final g in widget.data.lorebookGroups) g.id: g};
      for (final gid in selectedStory.attachedLoreGroupIds) {
        final g = groupById[gid];
        if (g == null) continue;
        for (final e in g.customAudioEntries) {
          if (!seen.add(e.id.toLowerCase())) continue;
          final normalized = TextWorldAssetRef.isScopedRef(e.fileName)
              ? e
              : e.copyWith(
                  fileName: TextWorldAssetRef.worldRef(g.id, e.fileName),
                );
          items.add((
            entry: normalized,
            sourceLabel: '世界观 · ${g.name}',
            isInherited: true,
          ));
        }
      }
      if (selectedStory.useGeneralAssets) {
        for (final e in widget.data.generalAssets.customAudioEntries) {
          if (!seen.add(e.id.toLowerCase())) continue;
          final normalized = TextWorldAssetRef.isScopedRef(e.fileName)
              ? e
              : e.copyWith(fileName: TextWorldAssetRef.generalRef(e.fileName));
          items.add((
            entry: normalized,
            sourceLabel: '通用素材库',
            isInherited: true,
          ));
        }
      }
      return CodexAudioLibraryView(
        scopeLabel: selectedStory.title,
        storyIdForAudition: selectedStory.id,
        soundscape: widget.data.soundscape,
        actions: widget.actions,
        items: items,
        onImportAudio: widget.actions.onImportScopedAudio == null
            ? null
            : (kind) => widget.actions.onImportScopedAudio!(
                storyId: selectedStory.id,
                kindHint: kind,
              ),
        onEditAudio: widget.actions.onUpdateScopedAudio == null
            ? null
            : (e) => widget.actions.onUpdateScopedAudio!(
                e,
                storyId: selectedStory.id,
              ),
        onDeleteAudio: widget.actions.onDeleteScopedAudio == null
            ? null
            : (e) => widget.actions.onDeleteScopedAudio!(
                e.id,
                storyId: selectedStory.id,
              ),
      );
    }
    if (_bucketKind == _CodexBucketKind.sharedGroup && selectedGroup != null) {
      for (final e in selectedGroup.customAudioEntries) {
        final normalized = TextWorldAssetRef.isScopedRef(e.fileName)
            ? e
            : e.copyWith(
                fileName: TextWorldAssetRef.worldRef(
                  selectedGroup.id,
                  e.fileName,
                ),
              );
        items.add((
          entry: normalized,
          sourceLabel: '世界观 · ${selectedGroup.name}',
          isInherited: false,
        ));
      }
      return CodexAudioLibraryView(
        scopeLabel: selectedGroup.name,
        storyIdForAudition: null,
        soundscape: widget.data.soundscape,
        actions: widget.actions,
        items: items,
        groupIdForScope: selectedGroup.id,
        onImportAudio: widget.actions.onImportScopedAudio == null
            ? null
            : (kind) => widget.actions.onImportScopedAudio!(
                groupId: selectedGroup.id,
                kindHint: kind,
              ),
        onEditAudio: widget.actions.onUpdateScopedAudio == null
            ? null
            : (e) => widget.actions.onUpdateScopedAudio!(
                e,
                groupId: selectedGroup.id,
              ),
        onDeleteAudio: widget.actions.onDeleteScopedAudio == null
            ? null
            : (e) => widget.actions.onDeleteScopedAudio!(
                e.id,
                groupId: selectedGroup.id,
              ),
      );
    }
    for (final e in widget.data.generalAssets.customAudioEntries) {
      final normalized = TextWorldAssetRef.isScopedRef(e.fileName)
          ? e
          : e.copyWith(fileName: TextWorldAssetRef.generalRef(e.fileName));
      items.add((
        entry: normalized,
        sourceLabel: '通用素材库',
        isInherited: false,
      ));
    }
    return CodexAudioLibraryView(
      scopeLabel: '通用素材库',
      storyIdForAudition: null,
      soundscape: widget.data.soundscape,
      actions: widget.actions,
      items: items,
      isGeneralPool: true,
      generalAssets: widget.data.generalAssets,
      onImportAudio: widget.actions.onImportScopedAudio == null
          ? null
          : (kind) => widget.actions.onImportScopedAudio!(
              isGeneral: true,
              kindHint: kind,
            ),
      onEditAudio: widget.actions.onUpdateScopedAudio == null
          ? null
          : (e) => widget.actions.onUpdateScopedAudio!(e, isGeneral: true),
      onDeleteAudio: widget.actions.onDeleteScopedAudio == null
          ? null
          : (e) => widget.actions.onDeleteScopedAudio!(e.id, isGeneral: true),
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
                              story.isThirdPartyEngine
                                  ? l.textStudio_boardNotesBackground
                                  : l.textStudio_memoryTitle,
                              style: UiText.sans(11.5, color: c.muted),
                            ),
                            TextStudioInputField(
                              controller: _memoryCtrl,
                              minLines: 5,
                              maxLines: 14,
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
                              story.isThirdPartyEngine
                                  ? l.textStudio_boardNotesDirector
                                  : l.textStudio_authorsNoteTitle,
                              style: UiText.sans(11.5, color: c.muted),
                            ),
                            TextStudioInputField(
                              controller: _authorsNoteCtrl,
                              minLines: 5,
                              maxLines: 14,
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
                  if (story.isThirdPartyEngine &&
                      widget.actions.onBindStoryPersona != null)
                    Row(
                      spacing: 10,
                      children: [
                        Text(
                          '绑定主角 ({{user}})',
                          style: UiText.sans(11.5, color: c.muted),
                        ),
                        SizedBox(
                          width: 240,
                          child: Container(
                            height: 30,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: c.control,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: c.border),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: widget.data.personas.any(
                                        (p) => p.id == story.personaId,
                                      )
                                    ? story.personaId
                                    : '',
                                isExpanded: true,
                                dropdownColor: c.raised,
                                style: UiText.sans(12, color: c.ink),
                                items: [
                                  DropdownMenuItem<String>(
                                    value: '',
                                    child: Text(
                                      '不绑定人设',
                                      style: UiText.sans(12, color: c.faint),
                                    ),
                                  ),
                                  for (final p in widget.data.personas)
                                    DropdownMenuItem<String>(
                                      value: p.id,
                                      child: Text(
                                        p.isDefault ? '${p.name}（默认）' : p.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: (val) => widget.actions
                                    .onBindStoryPersona!(
                                      story.id,
                                      val == null || val.isEmpty ? null : val,
                                    ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  if (story.isOfficialEngine && sharedGroups.isNotEmpty)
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

  Widget _buildActiveStoryCastFooter(BuildContext context) {
    final c = context.ui;
    final story = widget.data.activeStory!;
    final protag = widget.data.activePersona;
    final cast = widget.data.activeMountedCast;
    final all = <TextPersona>[
      if (protag != null) protag,
      ...cast,
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Row(
            children: [
              Text('当前活跃故事', style: UiText.sans(10.5, color: c.faint)),
              const Spacer(),
              if (widget.actions.onOpenWorkbenchForStory != null)
                InkWell(
                  onTap: () =>
                      widget.actions.onOpenWorkbenchForStory!(story.id),
                  child: Text(
                    '回到故事 →',
                    style: UiText.sans(10.5, color: c.muted),
                  ),
                ),
            ],
          ),
          Row(
            spacing: 6,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: CharacterLibraryTone.castDot(c),
                  shape: BoxShape.circle,
                ),
              ),
              Expanded(
                child: Text(
                  story.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(12, weight: FontWeight.w600, color: c.ink),
                ),
              ),
            ],
          ),
          if (all.isEmpty)
            Text('尚未绑定主角或参演角色', style: UiText.sans(10.5, color: c.faint))
          else
            Row(
              spacing: 5,
              children: [
                for (final p in all.take(5))
                  TextPersonaAvatar(
                    persona: p,
                    imageResolver: widget.data.visualImageResolver,
                    size: 24,
                    radius: 6,
                    borderColor: p.id == protag?.id ? c.strong : c.border,
                    onTap: () => setState(() {
                      _bucketKind = _CodexBucketKind.personas;
                      _editingPersonaId = p.id;
                    }),
                  ),
                const SizedBox(width: 2),
                Flexible(
                  child: Text(
                    '${protag != null ? '1 主角' : '无主角'} · ${cast.length} 参演',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(10.5, color: c.muted),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildPersonaLibrarySection(
    BuildContext context,
    bool twoCol, {
    required double availableWidth,
  }) {
    final c = context.ui;
    final personas = widget.data.personas;
    final activeStory = widget.data.activeStory;
    final canBindToActive =
        activeStory != null && activeStory.isThirdPartyEngine;
    final cardInnerWidth =
        ((twoCol ? (availableWidth - 12.0) / 2.0 : availableWidth) - 34.0)
            .clamp(160.0, 990.0);

    if (personas.isEmpty) {
      return Container(
        key: const Key('codex-personas-empty'),
        padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 24),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.border),
        ),
        child: Column(
          spacing: 10,
          children: [
            TextCodexIcon.personas(size: 32, color: c.faint),
            Text(
              '还没有角色或常驻实体',
              style: UiText.sans(13.5, weight: FontWeight.w600, color: c.ink),
            ),
            Text(
              '创建你的跨世界 OC、常驻搭档或演出道具（如苍羽澪、旧无线电），可一次配好 PNG 头像与差分立绘，在任意故事里一键绑定为主角 {{user}} 或挂载参演。',
              textAlign: TextAlign.center,
              style: UiText.sans(12, color: c.muted, height: 1.5),
            ),
            const SizedBox(height: 4),
            UiChipButton(
              primary: true,
              onPressed: _createAndOpenCharacter,
              children: const [
                Icon(Icons.add, size: 14),
                Text('创建第一个角色档案'),
              ],
            ),
          ],
        ),
      );
    }

    final countAll = personas.length;
    final countChars = personas.where((p) => !p.isEntity).length;
    final countEntities = personas.where((p) => p.isEntity).length;
    final countSprites = personas.where((p) => p.hasStageAssets).length;
    final countActive = personas
        .where(
          (p) =>
              activeStory != null &&
              (activeStory.personaId == p.id ||
                  activeStory.mountedPersonaIds.contains(p.id)),
        )
        .length;

    final query = _personaSearchCtrl.text.trim().toLowerCase();
    final filtered = personas
        .where((p) {
          switch (_personaFilter) {
            case _PersonaLibraryFilter.characters:
              if (p.isEntity) return false;
              break;
            case _PersonaLibraryFilter.entities:
              if (!p.isEntity) return false;
              break;
            case _PersonaLibraryFilter.withSprites:
              if (!p.hasStageAssets) return false;
              break;
            case _PersonaLibraryFilter.activeStory:
              if (activeStory == null ||
                  (activeStory.personaId != p.id &&
                      !activeStory.mountedPersonaIds.contains(p.id))) {
                return false;
              }
              break;
            case _PersonaLibraryFilter.all:
              break;
          }
          if (query.isNotEmpty) {
            final hay =
                '${p.name} ${p.effectiveStageId} ${p.summary} ${p.description}'
                    .toLowerCase();
            if (!hay.contains(query)) return false;
          }
          return true;
        })
        .toList(growable: false);

    Widget buildCard(TextPersona p) {
      final isProtag = activeStory?.personaId == p.id;
      final isMounted =
          !isProtag &&
          (activeStory?.mountedPersonaIds.contains(p.id) ?? false);
      final st = p.stageEntity;
      final hasSprites = p.hasStageAssets && st != null;
      final silhouetteRef = hasSprites
          ? (() {
              final f = st.resolveRenderFiles().bodyFile;
              return (f != null && f.isNotEmpty)
                  ? TextPersona.makeAssetRef(p.id, f)
                  : null;
            })()
          : null;
      final silhouetteProvider =
          (silhouetteRef != null && widget.data.visualImageResolver != null)
          ? widget.data.visualImageResolver!('', silhouetteRef)
          : null;

      return Container(
        key: Key('codex-persona-${p.id}'),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: isProtag ? c.strong : c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            // 立绘氛围卡：右侧极克制的低透明立绘剪影，仅在有立绘时显现，零干扰正文阅读
            if (silhouetteProvider != null)
              Positioned(
                right: -6,
                top: 0,
                bottom: 0,
                width: 126,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: c.dark ? 0.14 : 0.10,
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (bounds) => const LinearGradient(
                        begin: Alignment.centerRight,
                        end: Alignment.centerLeft,
                        colors: [
                          Color(0xD8000000),
                          Color(0x55000000),
                          Color(0x00000000),
                        ],
                        stops: [0.0, 0.45, 1.0],
                      ).createShader(bounds),
                      child: Image(
                        image: silhouetteProvider,
                        fit: p.isEntity ? BoxFit.contain : BoxFit.cover,
                        alignment: p.isEntity
                            ? Alignment.centerRight
                            : Alignment.topRight,
                        filterQuality: FilterQuality.low,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ),

            Padding(
              padding: const EdgeInsets.fromLTRB(16, 15, 16, 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: twoCol ? MainAxisSize.max : MainAxisSize.min,
                spacing: 11,
                children: [
                  // 顶部：圆角方 PNG 头像 + 名称 + 仅固有属性标签（默认 / 实体）+ tok
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 12,
                    children: [
                      TextPersonaAvatar(
                        persona: p,
                        imageResolver: widget.data.visualImageResolver,
                        size: 48,
                        radius: 10,
                        onTap: () => setState(() => _editingPersonaId = p.id),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 4,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.sans(
                                    14.5,
                                    weight: FontWeight.w700,
                                    color: c.ink,
                                  ),
                                ),
                                if (p.isEntity) _monochromeTag(c, '实体'),
                                if (p.isDefault && !p.isEntity)
                                  _monochromeTag(c, '默认'),
                              ],
                            ),
                            if (p.summary.trim().isNotEmpty)
                              Text(
                                p.summary.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.sans(12, color: c.muted),
                              ),
                          ],
                        ),
                      ),
                      Text(
                        '${p.estimatedTokens} tok',
                        style: UiText.mono(10.5, color: c.faint),
                      ),
                    ],
                  ),

                  // 可选主角视角提示条
                  if (!p.isEntity && p.povHint.trim().isNotEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5.5,
                      ),
                      decoration: BoxDecoration(
                        color: c.control,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: c.border),
                      ),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '主角视角：',
                              style: UiText.sans(
                                11,
                                weight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                            TextSpan(
                              text: p.povHint.trim(),
                              style: UiText.sans(11, color: c.muted),
                            ),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),

                  // 档案摘要 + 右下角紧凑叠牌立绘盒：
                  // 前两行始终占满全宽自然排版；从第 3–4 行起立绘盒稳贴右下角，多余正文顺畅绕排在左下。
                  (() {
                    final desc = p.description.trim();
                    final descStyle = UiText.sans(
                      12,
                      color: c.muted,
                      height: 1.58,
                    );
                    final spritePill = hasSprites
                        ? _buildSpriteStrip(context, p, st)
                        : null;
                    Widget? body;
                    if (spritePill != null && desc.isNotEmpty) {
                      final split = _splitDescAfterTwoLines(
                        desc,
                        descStyle,
                        cardInnerWidth,
                        Directionality.of(context),
                      );
                      final bottomZone = split.rest.isNotEmpty
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              spacing: 12,
                              children: [
                                Expanded(
                                  child: Text(
                                    split.rest,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: descStyle,
                                  ),
                                ),
                                spritePill,
                              ],
                            )
                          : Align(
                              alignment: Alignment.bottomRight,
                              child: spritePill,
                            );
                      body = Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: twoCol
                            ? MainAxisSize.max
                            : MainAxisSize.min,
                        spacing: split.rest.isNotEmpty ? 4 : 10,
                        children: [
                          Text(
                            split.top,
                            maxLines: 2,
                            overflow: TextOverflow.clip,
                            style: descStyle,
                          ),
                          if (twoCol)
                            Expanded(
                              child: Align(
                                alignment: Alignment.bottomLeft,
                                child: bottomZone,
                              ),
                            )
                          else
                            bottomZone,
                        ],
                      );
                    } else if (spritePill != null) {
                      body = Align(
                        alignment: Alignment.bottomRight,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: spritePill,
                        ),
                      );
                    } else if (desc.isNotEmpty) {
                      body = Align(
                        alignment: Alignment.topLeft,
                        child: Text(
                          desc,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: descStyle,
                        ),
                      );
                    }
                    if (twoCol) {
                      return Expanded(child: body ?? const SizedBox.shrink());
                    }
                    return body ?? const SizedBox.shrink();
                  })(),

                  // 底部动作条：单点低饱和外框+填色状态按钮，窄卡宽下自动折行零溢出
                  Container(
                    padding: const EdgeInsets.only(top: 10),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: c.border.withValues(alpha: 0.7)),
                      ),
                    ),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (canBindToActive &&
                                !p.isEntity &&
                                widget.actions.onBindStoryPersona != null)
                              _CardStatusPillButton(
                                active: isProtag,
                                isLead: true,
                                label: isProtag ? '当前主角 {{user}}' : '绑为主角',
                                onTap: () => widget.actions.onBindStoryPersona!(
                                  activeStory.id,
                                  isProtag ? null : p.id,
                                ),
                              ),
                            if (canBindToActive &&
                                !isProtag &&
                                widget.actions.onToggleStoryMountedPersona !=
                                    null)
                              _CardStatusPillButton(
                                active: isMounted,
                                isLead: false,
                                label: isMounted
                                    ? (p.isEntity ? '已挂载' : '已参演')
                                    : (p.isEntity ? '+ 挂载到本故事' : '+ 挂载参演'),
                                onTap: () =>
                                    widget.actions.onToggleStoryMountedPersona!(
                                      activeStory.id,
                                      p.id,
                                    ),
                              ),
                            if (!p.isEntity &&
                                !p.isDefault &&
                                widget.actions.onSetDefaultPersona != null)
                              InkWell(
                                borderRadius: BorderRadius.circular(5),
                                onTap: () =>
                                    widget.actions.onSetDefaultPersona!(p.id),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    '设为默认',
                                    style: UiText.sans(11.5, color: c.muted),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 4,
                          children: [
                            UiChipButton(
                              key: Key('codex-persona-edit-${p.id}'),
                              height: 26,
                              onPressed: () =>
                                  setState(() => _editingPersonaId = p.id),
                              children: const [Text('编辑档案与立绘')],
                            ),
                            if (widget.actions.onDeletePersona != null)
                              IconButton(
                                tooltip: context.l10n.common_delete,
                                onPressed: () =>
                                    widget.actions.onDeletePersona!(p.id),
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 15,
                                  color: c.muted,
                                ),
                                visualDensity: VisualDensity.compact,
                                constraints: const BoxConstraints(
                                  minWidth: 26,
                                  minHeight: 26,
                                ),
                                padding: EdgeInsets.zero,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        // 搜索框 + 过滤胶囊条
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 260,
              child: TextStudioInputField(
                controller: _personaSearchCtrl,
                hint: '搜索名称、简介、舞台 ID 或标注…',
                onChanged: (_) => setState(() {}),
              ),
            ),
            _CodexFilterChip(
              label: '全部 $countAll',
              selected: _personaFilter == _PersonaLibraryFilter.all,
              onTap: () => setState(
                () => _personaFilter = _PersonaLibraryFilter.all,
              ),
            ),
            _CodexFilterChip(
              label: '角色 $countChars',
              selected: _personaFilter == _PersonaLibraryFilter.characters,
              onTap: () => setState(
                () => _personaFilter = _PersonaLibraryFilter.characters,
              ),
            ),
            _CodexFilterChip(
              label: '实体/道具 $countEntities',
              selected: _personaFilter == _PersonaLibraryFilter.entities,
              onTap: () => setState(
                () => _personaFilter = _PersonaLibraryFilter.entities,
              ),
            ),
            _CodexFilterChip(
              label: '含演出立绘 $countSprites',
              selected: _personaFilter == _PersonaLibraryFilter.withSprites,
              onTap: () => setState(
                () => _personaFilter = _PersonaLibraryFilter.withSprites,
              ),
            ),
            if (activeStory != null)
              _CodexFilterChip(
                label: '当前故事已用 $countActive',
                selected: _personaFilter == _PersonaLibraryFilter.activeStory,
                onTap: () => setState(
                  () => _personaFilter = _PersonaLibraryFilter.activeStory,
                ),
              ),
          ],
        ),

        if (filtered.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.border),
            ),
            child: Text(
              '没有匹配的角色或实体',
              textAlign: TextAlign.center,
              style: UiText.sans(12.5, color: c.faint),
            ),
          )
        else if (!twoCol)
          Column(
            spacing: 12,
            children: [for (final p in filtered) buildCard(p)],
          )
        else
          Column(
            spacing: 12,
            children: [
              for (var i = 0; i < filtered.length; i += 2)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      Expanded(child: buildCard(filtered[i])),
                      if (i + 1 < filtered.length)
                        Expanded(child: buildCard(filtered[i + 1]))
                      else
                        const Expanded(child: SizedBox.shrink()),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }

  ({String top, String rest}) _splitDescAfterTwoLines(
    String text,
    TextStyle style,
    double maxWidth,
    TextDirection textDirection,
  ) {
    if (text.isEmpty || maxWidth <= 40) return (top: text, rest: '');
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 2,
      textDirection: textDirection,
    )..layout(maxWidth: maxWidth);
    if (!tp.didExceedMaxLines) {
      tp.dispose();
      return (top: text, rest: '');
    }
    final lines = tp.computeLineMetrics();
    if (lines.length < 2) {
      tp.dispose();
      return (top: text, rest: '');
    }
    final line2 = lines[1];
    final endPos = tp.getPositionForOffset(
      Offset(line2.left + line2.width, line2.baseline),
    );
    tp.dispose();
    final splitIdx = endPos.offset.clamp(0, text.length);
    if (splitIdx <= 0 || splitIdx >= text.length) {
      return (top: text, rest: '');
    }
    return (
      top: text.substring(0, splitIdx).trimRight(),
      rest: text.substring(splitIdx).trimLeft(),
    );
  }

  Widget _monochromeTag(UiColors c, String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
    decoration: BoxDecoration(
      color: c.control,
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: c.border),
    ),
    child: Text(label, style: UiText.sans(10, color: c.muted)),
  );

  Widget _buildSpriteStrip(
    BuildContext context,
    TextPersona p,
    TextStageEntity st,
  ) {
    final resolver = widget.data.visualImageResolver;
    final defaultPose = st.layered
        ? (st.poses.where((x) => x.id == st.defaultPoseId).firstOrNull ??
              st.poses.firstOrNull)
        : null;
    final thumbs = <({ImageProvider? body, ImageProvider? head})>[];
    if (st.layered) {
      if (st.variants.isNotEmpty) {
        for (final h in st.variants.take(3)) {
          final bodyFile = defaultPose?.bodyFileName;
          final headFile = defaultPose?.headOverrides[h.id] ?? h.fileName;
          thumbs.add((
            body: bodyFile != null && resolver != null
                ? resolver('', TextPersona.makeAssetRef(p.id, bodyFile))
                : null,
            head: resolver != null
                ? resolver('', TextPersona.makeAssetRef(p.id, headFile))
                : null,
          ));
        }
      } else {
        for (final pose in st.poses.take(3)) {
          thumbs.add((
            body: resolver != null
                ? resolver('', TextPersona.makeAssetRef(p.id, pose.bodyFileName))
                : null,
            head: null,
          ));
        }
      }
    } else {
      for (final v in st.variants.take(3)) {
        thumbs.add((
          body: resolver != null
              ? resolver('', TextPersona.makeAssetRef(p.id, v.fileName))
              : null,
          head: null,
        ));
      }
    }

    final titleLine = st.layered
        ? '头身分离 · ${st.poses.length} 姿 × ${st.variants.length} 表'
        : '单图差分 · ${st.variants.length} 张状态';
    final slotPart = st.defaultSlot != null
        ? ' · ${st.defaultSlot!.labelZh}'
        : '';
    final metaLine =
        'id=${p.effectiveStageId}$slotPart · ${st.defaultFlip ? '镜像' : '正向'}';

    return _PersonaSpriteDeckPill(
      key: Key('codex-persona-sprite-pill-${p.id}'),
      titleLine: titleLine,
      metaLine: metaLine,
      thumbs: thumbs,
      isProp: p.isEntity,
      onTap: () => setState(() => _editingPersonaId = p.id),
    );
  }

  Widget _buildEntryCard(
    BuildContext context,
    TextLorebookEntry entry,
    bool triggered, {
    LorebookTriggeredItem? hitItem,
    LorebookSkippedItem? skippedItem,
    bool isOfficialNai = false,
  }) {
    final c = context.ui;
    final l = context.l10n;
    final statusColor = lorebookStatusDotColor(
      c,
      entry,
      hit: hitItem,
      skipped: skippedItem,
    );
    final statusLabel = hitItem != null
        ? lorebookHitReasonLabel(hitItem)
        : (skippedItem != null
              ? lorebookSkipReasonLabel(skippedItem)
              : (entry.triggerMode == LorebookTriggerMode.constant
                    ? '常驻'
                    : (entry.triggerMode == LorebookTriggerMode.manual
                          ? '手动'
                          : (triggered
                                ? l.textStudio_loreHitCurrentStory
                                : l.textStudio_loreIdle))));
    final advMeta = <String>[
      if (entry.secondaryKeys.isNotEmpty) '次级词 ${entry.secondaryKeys.length}',
      if (entry.useRegex) '正则',
      if (entry.sticky > 0) '黏性${entry.sticky}',
      if (entry.cooldown > 0) '冷却${entry.cooldown}',
      if (entry.delay > 0) '延迟${entry.delay}',
      if (entry.priority != 100) '权重${entry.priority}',
    ];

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
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: UiBlockIcon(
                  LorebookCategories.resolveEntryIcon(
                    entry,
                    categoryIcons: _categoryIconsForCurrentBucket(),
                  ),
                  size: 15,
                  color: lorebookEntryIconColor(
                    c,
                    entry,
                    triggered: triggered || hitItem != null,
                  ),
                ),
              ),
              Expanded(
                child: Row(
                  spacing: 6,
                  children: [
                    Flexible(
                      child: Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          14,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                    ),
                    if (entry.category.isNotEmpty)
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
                          lorebookCategoryLabel(entry.category),
                          style: UiText.sans(10, color: c.muted),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: (hitItem != null || skippedItem != null)
                      ? statusColor.withValues(alpha: .12)
                      : c.control,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: (hitItem != null || skippedItem != null)
                        ? statusColor.withValues(alpha: .35)
                        : (triggered
                              ? c.strong.withValues(alpha: .45)
                              : c.border),
                  ),
                ),
                child: Text(
                  '$statusLabel · ${entry.estimatedTokens} tok',
                  style: UiText.mono(
                    10.5,
                    color: (hitItem != null || skippedItem != null)
                        ? statusColor
                        : (triggered ? c.ink : c.muted),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              if (!isOfficialNai &&
                  widget.actions.onConvertLoreToPersona != null)
                Tooltip(
                  message: '转为角色与实体档案',
                  child: InkWell(
                    onTap: () =>
                        widget.actions.onConvertLoreToPersona!(entry.id),
                    borderRadius: BorderRadius.circular(5),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        Icons.person_add_alt_1_outlined,
                        size: 14.5,
                        color: c.muted,
                      ),
                    ),
                  ),
                ),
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
          if (entry.keys.isNotEmpty || advMeta.isNotEmpty)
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
                for (final m in advMeta)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: c.control.withValues(alpha: .72),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: c.border.withValues(alpha: .85),
                      ),
                    ),
                    child: Text(m, style: UiText.mono(10.5, color: c.muted)),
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

class _CodexFilterChip extends StatelessWidget {
  const _CodexFilterChip({
    super.key,
    required this.label,
    required this.selected,
    this.accent = false,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final activeFg = accent ? c.accent : c.ink;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? (accent ? c.accent.withValues(alpha: .14) : c.raised)
              : c.control.withValues(alpha: .6),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? (accent ? c.accent : c.strong) : c.border,
          ),
        ),
        child: Text(
          label,
          style: UiText.sans(
            11,
            weight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? activeFg : c.muted,
          ),
        ),
      ),
    );
  }
}

class _CodexSidebarItem extends StatefulWidget {
  const _CodexSidebarItem({
    super.key,
    required this.selected,
    required this.title,
    this.subtitle,
    required this.count,
    this.leading,
    required this.onTap,
    this.onDelete,
  });

  final bool selected;
  final String title;
  final String? subtitle;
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 1.5,
                  children: [
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        12,
                        weight: widget.selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: widget.selected ? c.ink : c.muted,
                      ),
                    ),
                    if (widget.subtitle != null &&
                        widget.subtitle!.trim().isNotEmpty)
                      Text(
                        widget.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(10, color: c.faint),
                      ),
                  ],
                ),
              ),
              if (_hover && widget.onDelete != null)
                Tooltip(
                  message: '删除设定包',
                  child: InkWell(
                    onTap: widget.onDelete,
                    borderRadius: BorderRadius.circular(4),
                    child: Icon(
                      Icons.delete_outline,
                      size: 13.5,
                      color: c.muted,
                    ),
                  ),
                )
              else
                Text(
                  '${widget.count}',
                  style: UiText.mono(10.5, color: c.faint),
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
            child: Padding(
              key: Key('codex-header-engine-${engine.name}'),
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
              child: TextStoryEngineBadge(
                engine: engine,
                forcePiIcon: true,
                size: 14,
                color: c.muted,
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

/// #7 故事设定库顶部全宽多行简介（默认舒展展示最多 3 行，超长自动显示「展开全部 / 收起」）。
class _CodexExpandableDescription extends StatefulWidget {
  const _CodexExpandableDescription({super.key, required this.text});

  final String text;

  @override
  State<_CodexExpandableDescription> createState() =>
      _CodexExpandableDescriptionState();
}

class _CodexExpandableDescriptionState
    extends State<_CodexExpandableDescription> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final trimmed = widget.text.trim();
    if (trimmed.isEmpty) return const SizedBox.shrink();
    final c = context.ui;
    final style = UiText.sans(12.5, color: c.muted, height: 1.55);
    final isZh = Localizations.localeOf(context).languageCode.startsWith('zh');

    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: trimmed, style: style),
          maxLines: 3,
          textDirection: Directionality.of(context),
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(
              trimmed,
              key: const Key('codex-header-description'),
              maxLines: _expanded ? null : 3,
              overflow: _expanded
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
              style: style,
            ),
            if (overflows)
              InkWell(
                key: const Key('codex-header-description-toggle'),
                onTap: () => setState(() => _expanded = !_expanded),
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 1,
                  ),
                  child: Text(
                    _expanded
                        ? (isZh ? '收起简介' : 'Show less')
                        : (isZh ? '展开全部' : 'Show more'),
                    style: UiText.sans(
                      11.5,
                      weight: FontWeight.w500,
                      color: c.accent,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _CardStatusPillButton extends StatelessWidget {
  const _CardStatusPillButton({
    required this.active,
    required this.isLead,
    required this.label,
    required this.onTap,
  });

  final bool active;
  final bool isLead;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final dot = isLead
        ? CharacterLibraryTone.leadDot(c)
        : CharacterLibraryTone.castDot(c);
    final bg = active
        ? (isLead
              ? CharacterLibraryTone.leadBg(c)
              : CharacterLibraryTone.castBg(c))
        : c.control;
    final rim = active
        ? (isLead
              ? CharacterLibraryTone.leadRim(c)
              : CharacterLibraryTone.castRim(c))
        : c.border;
    final fg = active
        ? (isLead
              ? CharacterLibraryTone.leadFg(c)
              : CharacterLibraryTone.castFg(c))
        : c.ink;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: rim),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            if (active)
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
            Text(
              label,
              style: UiText.sans(
                11.5,
                weight: active ? FontWeight.w600 : FontWeight.w500,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 角色库卡片右下角紧凑横向差分盒：左侧精简信息紧贴右侧最多 3 张叠牌缩略图，悬停时牌叠顺滑微扇展开。
class _PersonaSpriteDeckPill extends StatefulWidget {
  const _PersonaSpriteDeckPill({
    super.key,
    required this.titleLine,
    required this.metaLine,
    required this.thumbs,
    required this.isProp,
    required this.onTap,
  });

  final String titleLine;
  final String metaLine;
  final List<({ImageProvider? body, ImageProvider? head})> thumbs;
  final bool isProp;
  final VoidCallback onTap;

  @override
  State<_PersonaSpriteDeckPill> createState() => _PersonaSpriteDeckPillState();
}

class _PersonaSpriteDeckPillState extends State<_PersonaSpriteDeckPill> {
  bool _hovered = false;

  Widget _buildLayerImage(ImageProvider? provider) {
    if (provider == null) return const SizedBox.shrink();
    if (widget.isProp) {
      return Padding(
        padding: const EdgeInsets.all(3),
        child: Image(
          image: provider,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.low,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      );
    }
    return Transform.scale(
      scale: 1.7,
      alignment: const Alignment(0, -0.80),
      child: Image(
        image: provider,
        fit: BoxFit.cover,
        alignment: const Alignment(0, -0.80),
        filterQuality: FilterQuality.low,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final count = widget.thumbs.length.clamp(0, 3);
    final deckWidth = switch (count) {
      0 => 0.0,
      1 => 30.0,
      2 => _hovered ? 46.0 : 41.0,
      _ => _hovered ? 60.0 : 51.0,
    };

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: _hovered ? c.raised : c.panel,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: _hovered ? c.strong : c.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 9,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 148),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  spacing: 2,
                  children: [
                    Text(
                      widget.titleLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        11,
                        weight: FontWeight.w600,
                        color: c.ink,
                        height: 1.3,
                      ),
                    ),
                    Text(
                      widget.metaLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.mono(10, color: c.faint, height: 1.3),
                    ),
                  ],
                ),
              ),
              if (count > 0)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 210),
                  curve: Curves.easeOutCubic,
                  width: deckWidth,
                  height: 38,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (var idx = count - 1; idx >= 0; idx--)
                        _buildDeckCard(c, idx, widget.thumbs[idx]),
                    ],
                  ),
                ),
              AnimatedSlide(
                duration: const Duration(milliseconds: 160),
                offset: _hovered ? const Offset(0.15, 0) : Offset.zero,
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 12.5,
                  color: _hovered ? c.ink : c.faint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDeckCard(
    UiColors c,
    int idx,
    ({ImageProvider? body, ImageProvider? head}) thumb,
  ) {
    final dx = switch (idx) {
      0 => 0.0,
      1 => _hovered ? 14.0 : 10.0,
      _ => _hovered ? 27.0 : 19.0,
    };
    final dy = switch (idx) {
      0 => 0.0,
      1 => _hovered ? 0.0 : 1.0,
      _ => _hovered ? 1.0 : 2.0,
    };
    final scale = switch (idx) {
      0 => 1.0,
      1 => _hovered ? 0.95 : 0.93,
      _ => _hovered ? 0.90 : 0.86,
    };
    final angle = switch (idx) {
      0 => 0.0,
      1 => _hovered ? 0.056 : 0.035,
      _ => _hovered ? 0.105 : 0.07,
    };
    final dimAlpha = switch (idx) {
      0 => 0.0,
      1 => _hovered ? 0.08 : (c.dark ? 0.24 : 0.08),
      _ => _hovered ? 0.20 : (c.dark ? 0.42 : 0.16),
    };

    return AnimatedPositioned(
      duration: const Duration(milliseconds: 210),
      curve: Curves.easeOutCubic,
      left: dx,
      top: dy,
      width: 30,
      height: 38,
      child: Transform(
        alignment: Alignment.bottomCenter,
        transform: Matrix4.identity()
          ..rotateZ(angle)
          ..scaleByDouble(scale, scale, 1.0, 1.0),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: idx == 0 ? c.strong : c.border),
            boxShadow: idx == 0
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: c.dark ? 0.42 : 0.14,
                      ),
                      blurRadius: 7,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const TextStageCheckerboard(cellSize: 6),
              _buildLayerImage(thumb.body),
              _buildLayerImage(thumb.head),
              if (dimAlpha > 0)
                ColoredBox(color: Colors.black.withValues(alpha: dimAlpha)),
            ],
          ),
        ),
      ),
    );
  }
}

class _CodexKindCard extends StatelessWidget {
  const _CodexKindCard({
    required this.selected,
    required this.iconKind,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final bool selected;
  final TextCodexIconKind iconKind;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: selected ? c.accent.withValues(alpha: 0.12) : c.control,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? c.accent.withValues(alpha: 0.5) : c.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Row(
              spacing: 6,
              children: [
                TextCodexIcon(
                  iconKind,
                  size: 16,
                  color: selected ? c.accent : c.muted,
                ),
                Text(
                  title,
                  style: UiText.sans(
                    12,
                    weight: FontWeight.w600,
                    color: c.ink,
                  ),
                ),
              ],
            ),
            Text(
              subtitle,
              style: UiText.sans(10.5, color: c.faint, height: 1.35),
            ),
          ],
        ),
      ),
    );
  }
}

class _CodexFolderHeader extends StatefulWidget {
  const _CodexFolderHeader({
    super.key,
    required this.folder,
    required this.childCount,
    required this.highlighted,
    required this.onToggle,
    required this.onRename,
    required this.onDelete,
  });

  final TextCodexFolder folder;
  final int childCount;
  final bool highlighted;
  final VoidCallback onToggle;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  State<_CodexFolderHeader> createState() => _CodexFolderHeaderState();
}

class _CodexFolderHeaderState extends State<_CodexFolderHeader> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: widget.onToggle,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
          decoration: BoxDecoration(
            color: widget.highlighted
                ? c.accent.withValues(alpha: 0.14)
                : (_hovered ? c.hover : Colors.transparent),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: widget.highlighted
                  ? c.accent.withValues(alpha: 0.45)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            spacing: 5,
            children: [
              Icon(
                widget.folder.collapsed
                    ? Icons.keyboard_arrow_right_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 14,
                color: c.faint,
              ),
              TextCodexIcon.folder(size: 15, color: c.muted),
              Expanded(
                child: Text(
                  widget.folder.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    12,
                    weight: FontWeight.w600,
                    color: c.ink,
                  ),
                ),
              ),
              if (_hovered) ...[
                Tooltip(
                  message: '重命名文件夹',
                  child: InkWell(
                    onTap: widget.onRename,
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(
                        Icons.edit_outlined,
                        size: 13,
                        color: c.muted,
                      ),
                    ),
                  ),
                ),
                Tooltip(
                  message: '删除文件夹',
                  child: InkWell(
                    onTap: widget.onDelete,
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(
                        Icons.close_rounded,
                        size: 13.5,
                        color: c.error,
                      ),
                    ),
                  ),
                ),
              ] else
                Text(
                  '${widget.childCount}',
                  style: UiText.mono(10.5, color: c.faint),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
