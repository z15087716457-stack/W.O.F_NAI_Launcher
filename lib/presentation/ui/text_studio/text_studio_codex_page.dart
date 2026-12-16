import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../agent/agent_mark.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import 'text_codex_icons.dart';
import 'text_studio_character_workbench.dart';
import 'text_studio_codex_assets_views.dart';
import 'text_studio_contract.dart';
import 'text_studio_engine_badge.dart';

import '../../../data/models/game_project.dart';
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_inputs.dart';
import '../kit/ui_scrollable_row.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_menu.dart';
import '../world/world_desk.dart';
import '../work_library/jacket.dart';

enum _CodexBucketKind { personas, sharedGroup, unassigned }

enum _PersonaLibraryFilter {
  all,
  characters,
  entities,
  withSprites,
  activeStory,
}

/// Shared books and cast use the same editors as the workshop.
/// They remain available independently of individual play sessions.
class TextStudioCodexPage extends StatefulWidget {
  const TextStudioCodexPage({
    super.key,
    required this.data,
    required this.actions,
    this.charactersOnly = false,
  });

  final bool charactersOnly;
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

  final _visited = <CodexSubTab>{};
  String _bookQuery = '';
  String _personaQuery = '';
  TextPersona? _newPersona;

  @override
  void initState() {
    super.initState();
    if (widget.charactersOnly) _bucketKind = _CodexBucketKind.personas;
    _consumeJumpTarget();
    _ensureValidSelection();
  }

  @override
  void didUpdateWidget(covariant TextStudioCodexPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.charactersOnly != widget.charactersOnly) {
      _editingPersonaId = null;
      _selectedId = null;
      _bucketKind = widget.charactersOnly
          ? _CodexBucketKind.personas
          : _CodexBucketKind.sharedGroup;
    }
    if (widget.data.initialCodexPersonaId != null &&
        widget.data.initialCodexPersonaId !=
            oldWidget.data.initialCodexPersonaId) {
      _consumeJumpTarget();
    }
    if (widget.data.initialCodexSection != null &&
        widget.data.initialCodexSection != oldWidget.data.initialCodexSection) {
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
        if (desiredTab == CodexSubTab.characters) {
          _bucketKind = _CodexBucketKind.personas;
        }
        _subTab = desiredTab;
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

  List<TextLorebookEntry> _entriesForBucket(_CodexBucketKind kind, String? id) {
    return switch (kind) {
      _CodexBucketKind.personas => const [],

      _CodexBucketKind.sharedGroup =>
        widget.data.lorebooks
            .where((e) => e.storyId == null && e.groupId == id)
            .toList(),
      _CodexBucketKind.unassigned =>
        widget.data.lorebooks.where((e) => e.isUnassigned).toList(),
    };
  }

  void _createAndOpenCharacter() {
    final draft = widget.actions.onBeginPersona!();
    setState(() {
      _newPersona = draft;
      _editingPersonaId = draft.id;
      _personaQuery = '';
      _personaFilter = _PersonaLibraryFilter.all;
    });
  }

  void _ensureValidSelection() {
    if (_selectedId != null &&
        !widget.data.lorebookGroups.any((g) => g.id == _selectedId)) {
      _selectedId = null;
    }
    if (_newPersona?.id != _editingPersonaId) _newPersona = null;
    if (_newPersona == null &&
        _editingPersonaId != null &&
        !widget.data.personas.any((p) => p.id == _editingPersonaId)) {
      _editingPersonaId = null;
    }
  }

  void _openBook([TextLorebookGroup? group]) => setState(() {
    _bucketKind = _CodexBucketKind.sharedGroup;
    _selectedId = group?.id;
    _editingPersonaId = null;
    _subTab = CodexSubTab.lore;
  });

  void _openCast([String? id]) {
    if (widget.actions.onOpenCharacterLibrary case final open?) {
      open(id);
      return;
    }
    setState(() {
      _bucketKind = _CodexBucketKind.personas;
      _editingPersonaId = id;
      _selectedId = null;
    });
  }

  void _general(CodexSubTab tab) => setState(() {
    _bucketKind = _CodexBucketKind.unassigned;
    _subTab = tab;
    _selectedId = null;
  });

  Future<void> _edit({
    TextLorebookGroup? group,
    bool folder = false,
    TextCodexFolder? existing,
  }) async {
    final l = context.l10n;
    var name = existing?.name ?? group?.name ?? '',
        desc = group?.description ?? '';
    bool media = group?.isFullProject ?? false;
    final ok = await showStudioDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (ctx, refresh) {
          void submit() {
            if (name.trim().isNotEmpty) Navigator.pop(ctx, true);
          }

          return StudioDialogFrame(
            title: folder
                ? (existing == null ? l.gwShelfFolder : l.common_rename)
                : group == null
                ? l.gwWorldNew
                : l.common_edit,
            glyph: folder ? UiGlyphs.folder : UiGlyphs.book,
            body: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 14,
                children: [
                  StudioField(
                    label: folder ? l.gwShelfFolderName : l.gwWorldBookTitle,
                    child: StudioTextField(
                      key: const Key('codex-name'),
                      initialValue: name,
                      autofocus: true,
                      onChanged: (s) => refresh(() => name = s),
                      onSubmitted: (_) => submit(),
                    ),
                  ),
                  if (!folder) ...[
                    StudioField(
                      label: l.gwShelfDescription,
                      child: StudioTextField(
                        initialValue: desc,
                        onChanged: (s) => desc = s,
                        maxLines: 4,
                        minLines: 2,
                      ),
                    ),
                    if (group == null &&
                        widget.actions.onCreateCodexPack != null)
                      Row(
                        spacing: 14,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 3,
                              children: [
                                Text(
                                  l.gwShelfPack,
                                  style: UiText.sans(
                                    13,
                                    weight: FontWeight.w600,
                                    color: ctx.ui.ink,
                                  ),
                                ),
                                Text(
                                  l.gwShelfExtra,
                                  style: UiText.sans(12, color: ctx.ui.muted),
                                ),
                              ],
                            ),
                          ),
                          UiPressable(
                            onTap: () => refresh(() => media = !media),
                            builder: (ctx, _) => UiSwitch(value: media),
                          ),
                        ],
                      ),
                  ],
                ],
              ),
            ),
            actions: [
              StudioDialogBtn(
                label: l.common_cancel,
                onPressed: () => Navigator.pop(ctx),
              ),
              StudioDialogBtn(
                key: const Key('codex-save'),
                label: l.common_save,
                tone: StudioDialogBtnTone.primary,
                onPressed: name.trim().isEmpty ? null : submit,
              ),
            ],
          );
        },
      ),
    );
    final title = name.trim(), description = desc.trim();
    if (ok != true || !mounted) return;
    final a = widget.actions;
    if (existing != null) {
      a.onUpdateCodexFolder?.call(existing.id, name: title);
    } else if (folder) {
      a.onCreateCodexFolder?.call(title);
    } else if (group != null) {
      a.onUpdateLorebookGroup?.call(
        group.copyWith(name: title, description: description),
      );
    } else if (a.onCreateCodexPack case final create?) {
      final created = create(
        name: title,
        description: description,
        kind: media ? TextCodexPackKind.project : TextCodexPackKind.lorebook,
      );
      if (created != null) _openBook(created);
    } else {
      a.onCreateLorebookGroup?.call(name: title, description: description);
    }
  }

  Future<void> _remove(TextLorebookGroup group) async {
    final l = context.l10n;
    if (await confirmCodexRemoval(
      context,
      l.gwShelfRemove,
      group.name,
      l.gwShelfRemoveInfo,
    )) {
      widget.actions.onDeleteLorebookGroup?.call(group.id);
    }
  }

  List<GameProject>? _targets;
  List<GameProject> get _projects =>
      _targets ??= widget.actions.shelf?.projects() ?? const [];
  bool _uses(GameProject p, TextLorebookGroup g) =>
      p.world?.books.containsKey(g.id) == true;
  String _notice = '';

  Future<void> _chooseDestination(
    TextLorebookGroup g, {
    bool linking = false,
  }) async {
    final l = context.l10n, c = context.ui, a = widget.actions;
    final options = linking
        ? [
            for (final p in _projects)
              (id: p.id, label: p.title, active: _uses(p, g)),
          ]
        : [
            (id: '', label: l.gwWorldGroup, active: g.folderId == null),
            for (final folder in widget.data.codexFolders)
              (
                id: folder.id,
                label: folder.name,
                active: g.folderId == folder.id,
              ),
          ];
    final id = await showStudioDialog<String>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        title: linking ? l.gwShelfPick : l.gwShelfMove,
        subtitle: g.name,
        glyph: linking ? UiGlyphs.link : UiGlyphs.folder,
        body: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 3,
            children: [
              for (final choice in options)
                UiPressable(
                  key: ValueKey('codex-destination-${choice.id}'),
                  onTap: choice.active
                      ? null
                      : () => Navigator.pop(ctx, choice.id),
                  builder: (ctx, hover) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: hover && !choice.active ? c.hover : null,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Row(
                      spacing: 10,
                      children: [
                        UiGlyph(
                          linking ? UiGlyphs.dice : UiGlyphs.folder,
                          color: c.muted,
                          size: 15,
                        ),
                        Expanded(
                          child: Text(
                            choice.label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(13, color: c.ink),
                          ),
                        ),
                        if (choice.active)
                          UiGlyph(UiGlyphs.check, color: c.accent, size: 14)
                        else
                          UiGlyph(
                            UiGlyphs.chevronRight,
                            color: c.faint,
                            size: 12,
                          ),
                      ],
                    ),
                  ),
                ),
              if (linking)
                UiBtn(
                  tone: UiBtnTone.ghost,
                  onTap: () => Navigator.pop(ctx, ''),
                  children: [
                    const UiGlyph(UiGlyphs.plus, size: 14),
                    Flexible(child: Text(l.gwWorldCreate)),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
    if (id == null || !mounted) return;
    if (!linking) {
      a.onMoveCodexPackToFolder?.call(g.id, id.isEmpty ? null : id);
    } else if (id.isEmpty) {
      a.shelf!.create(g);
    } else {
      final saved = a.shelf!.link(id, g);
      setState(() {
        _targets = null;
        _notice = saved ? '${l.gwWorldLinked} · ${g.name}' : l.gwConflict;
      });
    }
  }

  Widget _bookActions(TextLorebookGroup group) {
    final a = widget.actions, l = context.l10n;
    return UiAnchoredMenu(
      right: true,
      trigger: (open) => UiIconBox(
        key: ValueKey('codex-menu-${group.id}'),
        glyph: UiGlyphs.more,
        tooltip: l.gwShelfIcon,
        onTap: open,
      ),
      items: [
        UiMenuItem(
          label: l.common_edit,
          glyph: UiGlyphs.pencil,
          onTap: () => _edit(group: group),
        ),
        if (a.shelf != null) ...[
          UiMenuItem(
            label: l.gwWorldCreate,
            glyph: UiGlyphs.dice,
            onTap: () => a.shelf!.create(group),
          ),
          UiMenuItem(
            label: l.gwShelfPick,
            glyph: UiGlyphs.link,
            onTap: () => _chooseDestination(group, linking: true),
          ),
        ],
        if (group.isLightweightLorebook &&
            a.onUpgradeCodexPackToProject != null)
          UiMenuItem(
            label: l.gwShelfExpand,
            glyph: UiGlyphs.layers,
            subtitle: l.gwShelfExtra,
            onTap: () => a.onUpgradeCodexPackToProject!(group.id),
          ),
        if (widget.data.codexFolders.isNotEmpty &&
            a.onMoveCodexPackToFolder != null)
          UiMenuItem(
            label: l.gwShelfMove,
            glyph: UiGlyphs.folder,
            onTap: () => _chooseDestination(group),
          ),
        if (a.onDeleteLorebookGroup != null)
          UiMenuItem(
            label: l.common_delete,
            glyph: UiGlyphs.trash,
            danger: true,
            divider: true,
            onTap: () => _remove(group),
          ),
      ],
    );
  }

  Widget _bookRow(TextLorebookGroup group, int count) {
    final c = context.ui, l = context.l10n;
    final used = _projects.where((p) => _uses(p, group)).length;
    final ink = group.isLightweightLorebook ? c.accent : c.goldInk;
    final countLabel = '$count ${l.gwWorldCount}';
    final note = [
      countLabel,
      '$used ${l.gwShelfUsed}',
      if (group.isFullProject) l.gwShelfPack,
      if (group.description.isNotEmpty) group.description,
    ].join('   ·   ');
    return UiPressable(
      key: ValueKey('codex-group-shared-${group.id}'),
      onTap: () => _openBook(group),
      builder: (ctx, hover) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        decoration: BoxDecoration(
          color: hover ? c.hover : null,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          spacing: 12,
          children: [
            Container(
              width: 43,
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ink.withValues(alpha: .09),
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(3),
                  right: Radius.circular(6),
                ),
                border: Border(
                  left: BorderSide(color: ink.withValues(alpha: .45), width: 3),
                ),
              ),
              child: UiGlyph(
                group.isLightweightLorebook ? UiGlyphs.book : UiGlyphs.globe,
                size: 17,
                color: ink,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(
                    group.name,
                    style: UiText.sans(
                      14,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  LayoutBuilder(
                    builder: (ctx, box) => Text(
                      box.maxWidth < 215 ? countLabel : note,
                      style: UiText.sans(12, color: c.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            if (widget.actions.shelf != null)
              UiBtn(
                key: ValueKey('codex-link-${group.id}'),
                size: UiBtnSize.small,
                onTap: () => _chooseDestination(group, linking: true),
                children: [Text(l.gwWorldAttach)],
              ),
            _bookActions(group),
          ],
        ),
      ),
    );
  }

  Widget _libraryTitle(bool cast, double width) {
    final c = context.ui,
        l = context.l10n,
        data = widget.data,
        a = widget.actions;
    final compact = width < 620;
    final small = width < 445;
    final description =
        '${l.roleCast} ${data.personas.where((p) => !p.isEntity).length}   ·   ${l.roleProps} ${data.personas.where((p) => p.isEntity).length}';
    return Row(
      spacing: 6,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 3,
            children: [
              Text(
                cast ? l.gwShelfCast : l.gwWorldCatalog,
                style: literaryType(small ? 21 : 24, c.ink),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (cast)
                Text(
                  description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(12, color: c.muted),
                ),
            ],
          ),
        ),
        if (cast && !compact)
          const _CodexFrameworkBadges(engines: TextStoryEngine.values),
        if (a.onReloadFromDisk != null)
          UiIconBox(
            key: const Key('codex-reload-disk-btn'),
            glyph: UiGlyphs.refresh,
            tooltip: l.common_refresh,
            onTap: () {
              setState(() {
                _targets = null;
                _notice = '';
              });
              a.onReloadFromDisk!();
            },
          ),
        if (cast) ...[
          if (a.onImportPersonaBundle != null)
            UiBtn(
              key: const Key('codex-import-charpack'),
              tooltip: l.gwShelfCastFile,
              tone: UiBtnTone.ghost,
              onTap: () async {
                final imported = await a.onImportPersonaBundle!();
                if (imported != null && mounted) {
                  setState(() => _editingPersonaId = imported.id);
                }
              },
              children: [
                const UiGlyph(UiGlyphs.upload, size: 14),
                if (!compact) Text(l.gwShelfCastFile),
              ],
            ),
          UiBtn(
            key: const Key('codex-add-persona'),
            tooltip: l.gwShelfCastNew,
            tone: UiBtnTone.solid,
            onTap: a.onBeginPersona == null ? null : _createAndOpenCharacter,
            children: [
              const UiGlyph(UiGlyphs.plus, size: 14),
              if (!small) Text(l.gwShelfCastNew),
            ],
          ),
        ] else
          UiBtn(
            key: const Key('codex-group-personas'),
            tone: UiBtnTone.ghost,
            tooltip: l.wlCharacters,
            onTap: _openCast,
            children: [
              const UiGlyph(UiGlyphs.user, size: 15),
              if (!small) Text(l.wlCharacters),
              const UiGlyph(UiGlyphs.external, size: 11),
            ],
          ),
        if (cast && a.onToggleAgent != null) _toggleAgent(),
      ],
    );
  }

  Widget _catalogTabs(double width, int selected) {
    final l = context.l10n,
        c = context.ui,
        a = widget.actions,
        data = widget.data;
    final compact = width < 840, small = width < 720;
    final pool = data.generalAssets;
    final sections = [
      ('codex-books', l.gwWorldBooks, data.lorebookGroups.length),
      ('codex-backgrounds', l.gwArtBackground, pool.stageBackdrops.length),
      (
        'codex-sounds',
        l.gwShelfAudio,
        pool.visibleBuiltinCount +
            pool.customAudioEntries.length +
            pool.baseAudioEntries.length,
      ),
      (
        'codex-general-lore',
        l.gwShelfLoose,
        data.lorebooks.where((e) => e.isUnassigned).length,
      ),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: UiScrollableRow(
              shrinkWrap: true,
              spacing: small ? 15 : 26,
              children: [
                for (final (i, tab) in sections.indexed)
                  UiPressable(
                    key: Key(tab.$1),
                    onTap: () {
                      if (i == selected) return;
                      FocusScope.of(context).unfocus();
                      if (selected == 2 &&
                          data.soundscape.previewingId != null) {
                        a.onStopSoundscapePreview?.call();
                      }
                      if (i == 0) {
                        _openBook();
                      } else {
                        _general(_generalTabs[i - 1]);
                      }
                    },
                    builder: (_, over) => Container(
                      height: 56,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            width: 2,
                            color: i == selected
                                ? c.accent
                                : Colors.transparent,
                          ),
                        ),
                      ),
                      child: Row(
                        spacing: 7,
                        children: [
                          Text(
                            tab.$2,
                            style: UiText.sans(
                              13,
                              color: over || i == selected ? c.ink : c.muted,
                              weight: i == selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                          if (!small)
                            Text(
                              '${tab.$3}',
                              style: UiText.mono(
                                11,
                                color: i == selected ? c.accent : c.faint,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (selected == 0) ...[
            if (a.onCreateCodexFolder != null)
              UiIconBox(
                key: const Key('codex-new-folder'),
                glyph: UiGlyphs.folderPlus,
                tooltip: l.gwShelfFolder,
                onTap: () => _edit(folder: true),
              ),
            UiBtn(
              key: const Key('codex-import-pack'),
              tooltip: l.gwWorldImport,
              tone: UiBtnTone.ghost,
              onTap: a.onImportLorebookAsNewPack ?? a.onImportLorebook,
              children: [
                const UiGlyph(UiGlyphs.upload, size: 14),
                if (!compact) Text(l.gwWorldImport),
              ],
            ),
            UiBtn(
              key: const Key('codex-create-pack'),
              tooltip: l.gwWorldNew,
              tone: UiBtnTone.solid,
              onTap: () => _edit(),
              children: [
                const UiGlyph(UiGlyphs.plus, size: 14),
                if (!small) Text(l.gwWorldNew),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static const _generalTabs = [
    CodexSubTab.backdrops,
    CodexSubTab.audio,
    CodexSubTab.lore,
  ];
  Widget _catalog(double width) {
    final l = context.l10n;
    final search = UiSearchField(
      key: const Key('codex-search'),
      value: _bookQuery,
      hint: l.gwWorldShelfHint,
      debounce: const Duration(milliseconds: 110),
      onChanged: (v) => setState(() => _bookQuery = v),
    );
    return Column(
      key: const Key('text-studio-codex-catalog'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: SizedBox(width: width.clamp(0.0, 284.0), child: search),
        ),
        const SizedBox(height: 22),
        if (_notice.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              _notice,
              style: UiText.sans(12, color: context.ui.muted),
            ),
          ),
        ..._buildCodexFoldersAndPacksTree(context),
      ],
    );
  }

  Widget _editor(TextLorebookGroup? group) {
    final a = widget.actions,
        pool = widget.data.generalAssets,
        shelf = widget.actions.shelf;
    final name = group?.name ?? context.l10n.gwShelfLoose;
    final entries = _entriesForBucket(
      group == null
          ? _CodexBucketKind.unassigned
          : _CodexBucketKind.sharedGroup,
      group?.id,
    );
    final book = GameWorld(
      entries: entries.map((e) => e.copyWith(clearGroupId: true)),
      categories: group?.lorebookCategories ?? pool.lorebookCategories,
      icons: group?.lorebookCategoryIcons ?? pool.lorebookCategoryIcons,
    );
    return WorldDesk(
      key: ValueKey(group?.id),
      title: name,
      world: book,
      shelf: shelf,
      original: group,
      loose: group == null,
      artwork: shelf?.image ?? (id) => AssetImage(id),
      attach: shelf?.attach ?? () async => null,
      convert: a.onConvertLoreToPersona,
      exportWorldInfo: a.onExportWorldInfoScoped == null
          ? null
          : () =>
                a.onExportWorldInfoScoped!(filePrefix: name, entries: entries),
      change: (change) {
        change();
        if (group == null) {
          shelf?.loose(book);
        } else {
          shelf?.record(name, book, original: group.id);
        }
      },
    );
  }

  Widget _bookTabs(TextLorebookGroup group, double width) {
    final compact = width < 535;
    final c = context.ui, l = context.l10n;
    final light = group.isLightweightLorebook;
    return Wrap(
      spacing: 6,
      runSpacing: 7,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (compact)
          UiIconBox(
            key: const Key('codex-return'),
            glyph: UiGlyphs.arrowLeft,
            tooltip: l.gwWorldCatalog,
            size: 28,
            onTap: () => _openBook(),
          )
        else
          UiBtn(
            key: const Key('codex-return'),
            size: UiBtnSize.small,
            tone: UiBtnTone.ghost,
            onTap: () => _openBook(),
            children: [
              const UiGlyph(UiGlyphs.arrowLeft, size: 14),
              Text(l.gwWorldCatalog),
            ],
          ),
        if (!compact)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 6),
            width: 1,
            height: 14,
            color: c.border,
          ),
        if (!light)
          for (final tab in {
            CodexSubTab.lore: l.gwWorldBooks,
            CodexSubTab.backdrops: l.gwArtBackground,
            CodexSubTab.audio: l.gwShelfAudio,
            CodexSubTab.characters: l.gwShelfCastLinked,
          }.entries)
            UiFilterChip(
              padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 10),
              key: ValueKey('codex-subtab-${tab.key.name}'),
              label: tab.value,
              selected: _subTab == tab.key,
              onTap: () => setState(() => _subTab = tab.key),
            ),
        if (light && widget.actions.onUpgradeCodexPackToProject != null)
          UiBtn(
            key: const Key('codex-upgrade-pack-btn'),
            size: UiBtnSize.small,
            tone: UiBtnTone.ghost,
            tooltip: l.gwShelfExtra,
            onTap: () => widget.actions.onUpgradeCodexPackToProject!(group.id),
            children: [
              const UiGlyph(UiGlyphs.layers, size: 14),
              Text(l.gwShelfExpand),
            ],
          ),
        _bookActions(group),
      ],
    );
  }

  Widget _detail(TextLorebookGroup group) {
    final c = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 18,
      children: [
        if (_subTab != CodexSubTab.lore)
          Text(
            group.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: literaryType(23, c.ink),
          ),
        switch (_subTab) {
          CodexSubTab.lore => _editor(group),
          CodexSubTab.backdrops => _backdrops(group),
          CodexSubTab.audio => _audio(group),
          CodexSubTab.characters => CodexLinkedCharactersView(
            personas: widget.data.personas,
            group: group,
            imageResolver: widget.data.visualImageResolver,
            onToggleGroupPersona:
                widget.actions.onToggleWorldGroupPersona == null
                ? null
                : (pid) =>
                      widget.actions.onToggleWorldGroupPersona!(group.id, pid),
            onOpenPersonaLibrary: _openCast,
          ),
        },
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final cast = _bucketKind == _CodexBucketKind.personas;
    final catalog =
        _bucketKind == _CodexBucketKind.sharedGroup && _selectedId == null;
    final group = widget.data.lorebookGroups
        .where((g) => g.id == _selectedId)
        .firstOrNull;
    final allCustomAudioForMiniBar = <TextCustomAudioEntry>[
      for (final s in widget.data.stories) ...s.customAudioEntries,
      for (final g in widget.data.lorebookGroups) ...g.customAudioEntries,
      ...widget.data.generalAssets.baseAudioEntries,
      ...widget.data.generalAssets.customAudioEntries,
    ];

    final data = widget.data;
    final page = Column(
      children: [
        Expanded(
          child: _editingPersonaId != null
              ? TextStudioCharacterWorkbench(
                  creating: _newPersona != null,
                  persona:
                      _newPersona ??
                      data.personas.firstWhere(
                        (p) => p.id == _editingPersonaId,
                      ),
                  activeStory: data.activeStory,
                  actions: widget.actions,
                  imageResolver: data.visualImageResolver,
                  onBack: () => setState(() {
                    _editingPersonaId = null;
                    _newPersona = null;
                  }),
                )
              : LayoutBuilder(
                  builder: (context, box) {
                    final pad = box.maxWidth >= 820
                        ? 46.0
                        : box.maxWidth >= 570
                        ? 28.0
                        : 16.0;
                    final width = (box.maxWidth - pad * 2).clamp(0.0, 1024.0);
                    Widget scroll(String id, Widget child) =>
                        SingleChildScrollView(
                          key: PageStorageKey('shelf-$id'),
                          primary: false,
                          padding: EdgeInsets.fromLTRB(pad, 18, pad, 52),
                          child: Center(
                            child: SizedBox(width: width, child: child),
                          ),
                        );
                    if (cast) {
                      return scroll(
                        'cast',
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 18,
                          children: [
                            if (!widget.charactersOnly)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: UiBtn(
                                  key: const Key('codex-return'),
                                  size: UiBtnSize.small,
                                  tone: UiBtnTone.ghost,
                                  onTap: () => _openBook(),
                                  children: [
                                    const UiGlyph(UiGlyphs.arrowLeft, size: 14),
                                    Text(l.gwWorldCatalog),
                                  ],
                                ),
                              ),

                            _libraryTitle(true, width),
                            if (data.activeStory != null &&
                                data.personas.isNotEmpty &&
                                data.activeStory!.isThirdPartyEngine)
                              _storyCast(width),
                            _castShelf(width),
                          ],
                        ),
                      );
                    }
                    final index = group != null
                        ? 4
                        : catalog
                        ? 0
                        : _generalTabs.indexOf(_subTab) + 1;
                    if (group == null && !catalog) _visited.add(_subTab);
                    return Column(
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(pad, 24, pad, 0),
                          child: SizedBox(
                            width: width,
                            child: group != null
                                ? _bookTabs(group, width)
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _libraryTitle(false, width),
                                      _catalogTabs(width, index),
                                    ],
                                  ),
                          ),
                        ),
                        Expanded(
                          child: IndexedStack(
                            index: index,
                            sizing: StackFit.expand,
                            children: [
                              scroll('books', _catalog(width)),
                              if (_visited.contains(CodexSubTab.backdrops))
                                scroll('backdrops', _backdrops(null))
                              else
                                const SizedBox.shrink(),
                              if (_visited.contains(CodexSubTab.audio))
                                scroll('audio', _audio(null))
                              else
                                const SizedBox.shrink(),
                              if (_visited.contains(CodexSubTab.lore))
                                scroll('loose', _editor(null))
                              else
                                const SizedBox.shrink(),
                              if (group != null)
                                scroll('${group.id}-$_subTab', _detail(group)),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
        CodexMiniAudioBar(
          soundscape: widget.data.soundscape,
          allCustomEntries: allCustomAudioForMiniBar,
          builtinOverrides: widget.data.generalAssets.builtinSoundOverrides,
          onStopAll:
              widget.actions.onStopSoundscapePreview ??
              widget.actions.onSoundscapeFadeAll,
        ),
      ],
    );
    return ColoredBox(
      key: const Key('text-studio-lorebook-page'),
      color: c.page,
      child: WindowPaneInset(enabled: widget.charactersOnly, child: page),
    );
  }

  Widget _toggleAgent() => AgentToggleButton(
    expanded: widget.data.agentOpen,
    badge: widget.data.agentBadge,
    tooltip: context.l10n.textStudio_agentToggleTooltip,
    onPressed: widget.actions.onToggleAgent!,
  );

  String _source(String file, String? group) {
    return group == null
        ? TextWorldAssetRef.generalRef(file)
        : TextWorldAssetRef.worldRef(group, file);
  }

  Widget _backdrops(TextLorebookGroup? group) {
    final a = widget.actions;
    final id = group?.id;
    return CodexBackdropsGalleryView(
      key: ValueKey(id),
      source: (file) => _source(file, id),
      shelf: a.shelf,
      defaultBackdropId: group?.defaultBackdropId,

      imageResolver: widget.data.visualImageResolver,
      items: group?.stageBackdrops ?? widget.data.generalAssets.stageBackdrops,
      onSetDefaultBackdrop:
          id == null || a.onSetWorldGroupDefaultBackdrop == null
          ? null
          : (bgId) => a.onSetWorldGroupDefaultBackdrop!(
              id,
              group!.defaultBackdropId == bgId ? null : bgId,
            ),
      onImportBackdrop: a.onImportScopedBackdrop == null
          ? null
          : () => a.onImportScopedBackdrop!(groupId: id, isGeneral: id == null),
      onEditBackdrop: a.onUpdateScopedBackdrop == null
          ? null
          : (b) => a.onUpdateScopedBackdrop!(
              b,
              groupId: id,
              isGeneral: id == null,
            ),
      onDeleteBackdrop: a.onDeleteScopedBackdrop == null
          ? null
          : (b) => a.onDeleteScopedBackdrop!(
              b.id,
              groupId: id,
              isGeneral: id == null,
            ),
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
    final query = _bookQuery.trim().toLowerCase();
    final matching = {
      if (query.isNotEmpty)
        for (final e in widget.data.lorebooks)
          if (e.name.toLowerCase().contains(query) ||
              e.content.toLowerCase().contains(query) ||
              e.keys.any((k) => k.toLowerCase().contains(query)))
            e.groupId,
    };
    final groups =
        [
          for (final g in widget.data.lorebookGroups)
            if (query.isEmpty ||
                matching.contains(g.id) ||
                g.name.toLowerCase().contains(query) ||
                g.description.toLowerCase().contains(query))
              g,
        ]..sort((a, b) {
          final cmp = a.order.compareTo(b.order);
          return cmp != 0 ? cmp : a.createdAt.compareTo(b.createdAt);
        });

    final out = <Widget>[];
    for (final folder in folders) {
      final children = groups
          .where((g) => g.folderId == folder.id)
          .toList(growable: false);
      if (children.isEmpty && query.isNotEmpty) continue;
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
                onRename: () => _edit(folder: true, existing: folder),
                onDelete: () =>
                    widget.actions.onDeleteCodexFolder?.call(folder.id),
              ),
            ),
          );
        },
      );
      out.add(folderRow);
      if (!folder.collapsed || query.isNotEmpty) {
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
                        context.l10n.gwShelfDrop,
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
        .where(
          (g) => g.folderId == null || !validFolderIds.contains(g.folderId),
        )
        .toList(growable: false);

    if (rootPacks.isNotEmpty) {
      out.add(
        Container(
          padding: const EdgeInsets.only(top: 4, bottom: 12),
          margin: const EdgeInsets.only(bottom: 4),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          child: Row(
            spacing: 8,
            children: [
              Text(
                context.l10n.gwWorldGroup,
                style: UiText.sans(14, color: c.ink, weight: FontWeight.w600),
              ),
              Text(
                '${rootPacks.length}',
                style: UiText.mono(11, color: c.faint),
              ),
            ],
          ),
        ),
      );
      for (final g in rootPacks) {
        out.add(_buildDraggablePackItem(context, g));
      }
    }
    if (groups.isEmpty && (folders.isEmpty || query.isNotEmpty)) {
      out.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 78),
          child: Column(
            spacing: 12,
            children: [
              UiGlyph(
                query.isEmpty ? UiGlyphs.book : UiGlyphs.search,
                size: 28,
                color: c.faint,
              ),
              Text(
                query.isEmpty
                    ? context.l10n.gwWorldEmpty
                    : context.l10n.gwShelfNoMatch,
                style: UiText.sans(13, color: c.muted),
              ),
            ],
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
                  border: Border.all(color: active ? c.accent : c.border),
                ),
                child: Text(
                  context.l10n.gwAssetUnfile,
                  style: UiText.sans(10.5, color: active ? c.accent : c.faint),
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
    final itemWidget = _bookRow(g, loreCount);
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
                  border: Border(top: BorderSide(color: c.accent, width: 2)),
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

  void _handleFolderDropOnFolder(
    String draggedFolderId,
    String targetFolderId,
  ) {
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

  Widget _audio(TextLorebookGroup? group) {
    final a = widget.actions, data = widget.data;
    final id = group?.id;
    return CodexAudioLibraryView(
      scopeLabel: group?.name ?? context.l10n.gwAssets,
      soundscape: data.soundscape,
      actions: a,
      items: group?.customAudioEntries ?? data.generalAssets.customAudioEntries,
      source: (file) => _source(file, id),
      groupIdForScope: id,
      generalAssets: data.generalAssets,
      onEditAudio: a.onUpdateScopedAudio == null
          ? null
          : (e) =>
                a.onUpdateScopedAudio!(e, groupId: id, isGeneral: id == null),
      onDeleteAudio: a.onDeleteScopedAudio == null
          ? null
          : (e) => a.onDeleteScopedAudio!(
              e.id,
              groupId: id,
              isGeneral: id == null,
            ),
    );
  }

  Widget _storyCast(double width) {
    final c = context.ui, l = context.l10n, story = widget.data.activeStory!;
    final lead = widget.data.activePersona,
        cast = widget.data.activeMountedCast;
    final active = [if (lead != null) lead, ...cast];
    final back = widget.actions.onOpenWorkbenchForStory;
    final compact = width < 580;
    return Container(
      padding: const EdgeInsets.only(top: 2, bottom: 16),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        spacing: 12,
        children: [
          if (active.isNotEmpty)
            for (final person in active.take(compact ? 1 : 4))
              TextPersonaAvatar(
                persona: person,
                imageResolver: widget.data.visualImageResolver,
                size: 38,
                radius: 9,
                onTap: () => setState(() => _editingPersonaId = person.id),
              ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(
                  '${l.roleActive}  ·  ${story.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(13, weight: FontWeight.w600, color: c.ink),
                ),
                Text(
                  active.isEmpty
                      ? l.roleNoCast
                      : [
                          lead == null
                              ? l.roleNoLead
                              : '${l.roleLead}  ${lead.name}',
                          if (cast.isNotEmpty)
                            '${l.roleOthers}  ${cast.map((p) => p.name).join(' / ')}',
                        ].join('   ·   '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(11.5, color: c.muted),
                ),
              ],
            ),
          ),
          if (back != null)
            UiBtn(
              size: UiBtnSize.small,
              tone: UiBtnTone.ghost,
              onTap: () => back(story.id),
              tooltip: l.roleOpen,
              children: [
                if (width > 375) Text(l.roleOpen),
                const UiGlyph(UiGlyphs.arrowRight, size: 14),
              ],
            ),
        ],
      ),
    );
  }

  Widget _castShelf(double width) {
    final c = context.ui, l = context.l10n, personas = widget.data.personas;
    if (personas.isEmpty) {
      return Padding(
        key: const Key('codex-personas-empty'),
        padding: const EdgeInsets.fromLTRB(16, 82, 16, 42),
        child: Column(
          spacing: 10,
          children: [
            UiGlyph(UiGlyphs.userPlus, size: 27, color: c.faint),
            Text(
              l.rpCastEmpty,
              style: literaryType(18, c.ink),
              textAlign: TextAlign.center,
            ),
            Text(
              l.rpCastHint,
              style: UiText.sans(12.5, color: c.muted, height: 1.6),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }
    final story = widget.data.activeStory;
    final assigned = {
      if (story?.personaId != null) story!.personaId!,
      ...?story?.mountedPersonaIds,
    };
    bool matches(TextPersona p, _PersonaLibraryFilter filter) =>
        switch (filter) {
          _PersonaLibraryFilter.all => true,
          _PersonaLibraryFilter.characters => !p.isEntity,
          _PersonaLibraryFilter.entities => p.isEntity,
          _PersonaLibraryFilter.withSprites => p.hasStageAssets,
          _PersonaLibraryFilter.activeStory => assigned.contains(p.id),
        };
    final query = _personaQuery.trim().toLowerCase();
    final visible = personas
        .where(
          (p) =>
              matches(p, _personaFilter) &&
              (query.isEmpty ||
                  '${p.name} ${p.summary} ${p.effectiveStageId} ${p.description}'
                      .toLowerCase()
                      .contains(query)),
        )
        .toList();
    final two = width >= 810;
    return Column(
      spacing: 16,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: two ? 255 : width,
              child: UiSearchField(
                key: const Key('cast-search'),
                height: 34,
                value: _personaQuery,
                hint: l.roleSearch,
                debounce: Duration.zero,
                onChanged: (q) => setState(() => _personaQuery = q),
              ),
            ),
            for (final (item, label) in [
              (_PersonaLibraryFilter.all, l.wlAll),
              (_PersonaLibraryFilter.characters, l.roleCast),
              (_PersonaLibraryFilter.entities, l.roleProps),
              (_PersonaLibraryFilter.withSprites, l.rolePortraits),
              (_PersonaLibraryFilter.activeStory, l.roleEntered),
            ])
              UiFilterChip(
                label:
                    '$label ${personas.where((p) => matches(p, item)).length}',
                selected: _personaFilter == item,
                onTap: () => setState(() => _personaFilter = item),
              ),
          ],
        ),
        if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 50),
            child: Text(
              l.roleFindNone,
              textAlign: TextAlign.center,
              style: UiText.sans(13, color: c.muted),
            ),
          )
        else if (!two)
          for (final person in visible) _castCard(person)
        else
          for (var i = 0; i < visible.length; i += 2)
            Row(
              spacing: 16,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _castCard(visible[i])),
                Expanded(
                  child: i + 1 < visible.length
                      ? _castCard(visible[i + 1])
                      : const SizedBox.shrink(),
                ),
              ],
            ),
      ],
    );
  }

  Widget _castCard(TextPersona person) {
    final c = context.ui, l = context.l10n, actions = widget.actions;
    final stage = person.stageEntity;
    final casting = castActions(
      context,
      actions,
      person,
      widget.data.activeStory,
    );
    void edit() => setState(() => _editingPersonaId = person.id);
    final menu = [
      if (!person.isEntity && actions.onSetDefaultPersona != null)
        UiMenuItem(
          glyph: UiGlyphs.star,
          label: l.settings_setAsDefault,
          checked: person.isDefault,
          onTap: () =>
              actions.onSetDefaultPersona!(person.isDefault ? null : person.id),
        ),
      if (actions.onExportPersonaBundle != null)
        UiMenuItem(
          glyph: UiGlyphs.download,
          label: l.rolePack,
          onTap: () => actions.onExportPersonaBundle!(person.id),
        ),
      if (actions.onDeletePersona != null)
        UiMenuItem(
          glyph: UiGlyphs.trash,
          label: l.common_delete,
          danger: true,
          onTap: () async {
            if (await confirmCodexRemoval(
              context,
              l.roleDelete,
              person.name,
              l.roleDeleteHint,
            )) {
              actions.onDeletePersona!(person.id);
            }
          },
        ),
    ];
    final summary = person.summary.trim(),
        note = person.description.trim(),
        pov = person.povHint.trim();
    return LayoutBuilder(
      key: Key('codex-persona-${person.id}'),
      builder: (context, box) {
        final narrow = box.maxWidth < 380;
        final size = box.maxWidth < 320
            ? 64.0
            : narrow
            ? 83.0
            : 106.0;
        return UiPressable(
          onTap: edit,
          builder: (context, hover) => AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: EdgeInsets.all(narrow ? 12 : 16),
            decoration: BoxDecoration(
              color: hover ? c.raised : c.panel,
              border: Border.all(color: hover ? c.strong : c.border),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: narrow ? 12 : 16,
                  children: [
                    TextPersonaAvatar(
                      persona: person,
                      imageResolver: widget.data.visualImageResolver,
                      size: size,
                      radius: 10,
                      borderColor: c.line,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: [
                          Row(
                            spacing: 7,
                            children: [
                              Expanded(
                                child: Text(
                                  person.name,
                                  style: literaryType(narrow ? 18 : 20, c.ink),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (person.isDefault)
                                Tooltip(
                                  message: l.common_default,
                                  child: UiGlyph(
                                    UiGlyphs.star,
                                    size: 14,
                                    color: c.accent,
                                  ),
                                ),
                              if (person.isEntity)
                                Text(
                                  l.roleProps,
                                  style: UiText.sans(10.5, color: c.muted),
                                ),

                              if (menu.isNotEmpty)
                                UiAnchoredMenu(
                                  items: menu,
                                  trigger: (open) => UiIconBox(
                                    key: Key('cast-more-${person.id}'),
                                    glyph: UiGlyphs.more,
                                    tooltip: l.gwShelfIcon,
                                    onTap: open,
                                    size: 24,
                                  ),
                                ),
                            ],
                          ),
                          if (summary.isNotEmpty)
                            Text(
                              summary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                12.5,
                                color: c.ink,
                                weight: FontWeight.w500,
                              ),
                            ),
                          if (note.isNotEmpty)
                            Text(
                              note,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                12,
                                color: c.muted,
                                height: 1.6,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (!person.isEntity && pov.isNotEmpty)
                  Text(
                    '${l.rolePOV}   $pov',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(11.5, color: c.muted, height: 1.5),
                  ),
                Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: person.hasStageAssets && stage != null
                          ? _buildSpriteStrip(context, person, stage)
                          : Text(
                              person.effectiveStageId,
                              style: UiText.mono(11, color: c.muted),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                    ),
                    Text(
                      '${person.estimatedTokens} tok',
                      style: UiText.mono(10.5, color: c.faint),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.only(top: 10),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: c.line)),
                  ),
                  child: Row(
                    spacing: 4,
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 5,
                          children: [
                            for (final item in casting)
                              castButton(context, item),
                          ],
                        ),
                      ),
                      UiBtn(
                        key: Key('codex-persona-edit-${person.id}'),
                        size: UiBtnSize.small,
                        tone: UiBtnTone.ghost,
                        tooltip: l.common_edit,
                        onTap: edit,
                        children: [
                          const UiGlyph(UiGlyphs.pencil, size: 13),
                          if (!narrow) Text(l.common_edit),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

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
                ? resolver(
                    '',
                    TextPersona.makeAssetRef(p.id, pose.bodyFileName),
                  )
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

    final l = context.l10n;
    final titleLine = st.layered
        ? l.roleStacked(st.poses.length, st.variants.length)
        : l.roleFlatCount(st.variants.length);
    final metaLine = [
      p.effectiveStageId,
      if (st.defaultSlot != null) roleSlotName(context, st.defaultSlot!),
      if (st.defaultFlip) l.roleMirrored,
    ].join(' · ');

    return _PersonaSpriteDeckPill(
      key: Key('codex-persona-sprite-pill-${p.id}'),
      titleLine: titleLine,
      metaLine: metaLine,
      thumbs: thumbs,
      isProp: p.isEntity,
      onTap: () => setState(() => _editingPersonaId = p.id),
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

          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 9,
            children: [
              Flexible(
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
              if (count > 1)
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
                child: UiGlyph(
                  UiGlyphs.chevronRight,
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

class _CodexFolderHeader extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    return UiPressable(
      onTap: onToggle,
      builder: (_, hover) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: highlighted
              ? c.accent.withValues(alpha: .14)
              : hover
              ? c.hover
              : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: highlighted
                ? c.accent.withValues(alpha: .45)
                : Colors.transparent,
          ),
        ),
        child: Row(
          spacing: 5,
          children: [
            UiGlyph(
              folder.collapsed ? UiGlyphs.chevronRight : UiGlyphs.chevronDown,
              size: 11,
              color: c.faint,
            ),
            TextCodexIcon.folder(size: 15, color: c.muted),
            Expanded(
              child: Text(
                folder.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(12, weight: FontWeight.w600, color: c.ink),
              ),
            ),
            Text('$childCount', style: UiText.mono(10.5, color: c.muted)),
            UiAnchoredMenu(
              right: true,
              trigger: (open) => UiIconBox(
                glyph: UiGlyphs.more,
                tooltip: l.gwShelfIcon,
                size: 24,
                onTap: open,
              ),
              items: [
                UiMenuItem(
                  label: l.common_rename,
                  glyph: UiGlyphs.pencil,
                  onTap: onRename,
                ),
                UiMenuItem(
                  label: l.common_delete,
                  glyph: UiGlyphs.trash,
                  onTap: onDelete,
                  danger: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
