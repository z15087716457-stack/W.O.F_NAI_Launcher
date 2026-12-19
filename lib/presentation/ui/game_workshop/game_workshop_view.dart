import 'dart:async';
import 'dart:io';
import '../text_studio/text_studio_markdown.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import 'package:path/path.dart' as path;
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import '../../../core/utils/project_files.dart';
import '../viewer/viewer_contract.dart' show ViewerItem;
import '../viewer/viewer_filmstrip.dart';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/game_project.dart';
import '../../../data/models/orbit_style.dart';
import '../../../data/models/work_library.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_context_usage.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_inputs.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_slider.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import '../kit/ui_progress.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_anchored_menu.dart';
import '../world/world_desk.dart';
import '../world/world_shelf.dart';
import 'stage_picture.dart';
import '../writing_studio/writing_studio_contract.dart';
import 'design_contract.dart';
import 'art_desk.dart';
import '../agent/agent_parts.dart';
import '../../../data/models/text_studio/text_studio_models.dart'
    show estimateTextTokens;
import '../work_library/jacket.dart';
import 'scene_player.dart';
import 'trial_desk.dart';
import 'game_sounds.dart';
import 'rule_detail.dart';
import 'panel_mark.dart';
import 'program_surface.dart';
import 'node_asset_views.dart';
import 'node_creative_desk.dart';
import 'node_graph_canvas.dart';
import 'node_stage_runtime.dart';
import 'node_workshop_pages.dart';

part 'program_editor.dart';
part 'node_shell_part.dart';
part 'workshop_navigation.dart';
part 'workshop_files.dart';
part 'editor_templates.dart';
part 'design_studio.dart';
part 'team_settings.dart';
part 'story_direction.dart';
part 'project_fields.dart';
part 'scene_graph.dart';
part 'storyboard.dart';
part 'scene_editor.dart';
part 'panel_templates.dart';
part 'design_start.dart';
part 'trial_history.dart';
part 'trial_report.dart';
part 'workbench.dart';
part 'project_overview.dart';

part 'rule_editor.dart';
part 'rule_overview.dart';

class GameWorkshopView extends StatefulWidget {
  const GameWorkshopView({
    super.key,
    required this.projects,
    required this.storage,
    required this.unreadable,
    required this.trials,
    required this.designer,
    required this.surface,
    required this.importFile,
    required this.exportFile,
    required this.initial,
    required this.select,
    required this.save,
    required this.isGameListed,
    required this.publish,
    required this.share,
    this.copyTakeover,
    this.openTemplates,
    this.editingOpening = false,
    this.orbit,
    this.shelf,
    this.storyLink,
    this.art,
    this.sounds,
    required this.attach,
    required this.artwork,
  });
  final VoidCallback? Function(String)? storyLink;
  final TrialDesk trials;
  final WorkshopDesigner designer;
  final WorldShelf? shelf;
  final ArtDesk? art;
  final GameSounds? sounds;
  final OrbitActions? orbit;
  final ProgramSurface surface;
  final Future<GameProject?> Function() importFile;
  final ValueChanged<GameProject> exportFile;
  final List<GameProject> projects;
  final WorkshopStorage storage;
  final List<String> unreadable;
  final String? initial;
  final ValueChanged<String> select;
  final bool Function(GameProject) save;
  final bool Function(String) isGameListed;
  final LibraryWork? Function(GameProject) publish;
  final Future<bool> Function(GameProject) share;
  final ValueChanged<GameProject>? copyTakeover;
  final VoidCallback? openTemplates;
  final bool editingOpening;
  final Future<String?> Function() attach;
  final ImageProvider Function(String) artwork;
  @override
  State<GameWorkshopView> createState() => _GameWorkshopViewState();
}

class _GameWorkshopViewState extends State<GameWorkshopView> {
  final _start = GlobalKey<_DesignStartState>();
  late final projects = [...widget.projects];
  late GameProject? project =
      projects.where((p) => p.id == widget.initial).firstOrNull ??
      projects.firstOrNull;
  GameScene? scene;
  bool worldOpen = false;
  bool rules = false, notes = false, confirm = false, conflict = false;
  GameTrial? preview;
  late final StreamSubscription<GameTrial> _trials;
  String? editorId, _previewPanel;
  bool get authoring => editorId != null;
  bool creating = false, designerOpen = false;
  bool graphOpen = false, revealed = false, showScenes = false;
  bool settingsOpen = false, collapsed = false, drawerOpen = false;
  bool artOpen = false, checking = false;
  String? artFocus;
  NodeWorkshopPage nodePage = NodeWorkshopPage.create;
  String? nodeFocusId;
  GameNodeSession? _nodeSession;
  bool get overview =>
      !artOpen &&
      !settingsOpen &&
      !authoring &&
      !notes &&
      !rules &&
      !worldOpen &&
      document == null &&
      scene == null &&
      !graphOpen;
  bool get blind => project?.spoilerFree == true && !revealed;
  double designerWidth = 422;
  late final recycled = widget.storage.recycled();
  late double split = widget.storage.split;
  double dividerOffset = 0;
  final recentlyUsed = <String>[];
  File? document;
  Directory? fileRoot;
  late ProjectFileOrder fileOrder;
  List<String> pageOrder = [];
  ({Directory parent, bool folder, String suggestion})? pendingFile;
  final newFileKey = GlobalKey();
  StreamSubscription<FileSystemEvent>? fileChanges;
  Timer? reloadFiles;
  final expandedFolders = <String>{};
  bool filesOpen = true;
  final textFile = GlobalKey<_WorkshopTextState>();
  bool _saveFile() => textFile.currentState?.save() ?? true;
  int diskRevision = 0;
  @override
  void initState() {
    super.initState();
    if (project != null) recentlyUsed.add(project!.id);
    _watchProject();
    if (widget.unreadable.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showStudioDialog<void>(
          context: context,
          builder: (ctx) => StudioDialogFrame(
            title: ctx.l10n.gwUnreadableProjects,
            subtitle: ctx.l10n.gwUnreadableDetail,
            closeTooltip: ctx.l10n.common_close,
            glyph: UiGlyphs.alert,
            warning: true,
            width: 454,
            body: SelectableText(
              widget.unreadable.join('\n'),
              style: UiText.mono(12, color: ctx.ui.ink),
            ),
          ),
        );
      });
    }
    _trials = widget.trials.updates.listen((incoming) {
      if (!mounted || incoming.game.id != project?.id || incoming == preview) {
        return;
      }
      if (preview == null || preview?.id == incoming.id) {
        setState(() {
          if (preview != null) preview = GameTrial.decode(incoming.encode());
        });
      }
    });
    widget.designer.attach((
      flush: (id) => id != project?.id || _flush(),
      focus: (id) => id != project?.id
          ? null
          : project?.nodeEngine != null
          ? 'node/${nodePage.id}'
          : preview != null
          ? 'trial/${preview!.id}'
          : artOpen
          ? 'art/${artFocus ?? ''}'
          : editorId ??
                scene?.id ??
                document?.path ??
                (notes
                    ? 'notes'
                    : worldOpen
                    ? 'world'
                    : rules
                    ? 'rules'
                    : 'project'),
      replace: _receive,
      navigate: (next) {
        if (widget.editingOpening ||
            preview != null ||
            _start.currentState?.hasInput == true ||
            !_flush()) {
          return false;
        }
        if (next == null || (project?.id == next.id && !creating)) return true;
        _receive(next);
        _select(next);
        return true;
      },
    ));
  }

  void _receive(GameProject next) {
    if (!mounted) return;
    setState(() {
      final index = projects.indexWhere((p) => p.id == next.id);
      if (index < 0) {
        projects.insert(0, next);
      } else {
        projects[index] = next;
      }
      if (project?.id != next.id) return;
      final previous = project!;
      final wasBlind = blind;
      project = next;
      if (next.nodeEngine != null) {
        _nodeSession = GameNodeSession(next);
      } else {
        _nodeSession = null;
      }
      if (wasBlind != blind) {
        _watchProject();
        if (blind) document = null;
      } else if (!blind) {
        widget.storage.files(next);
      }
      scene = next.pages
          .where((s) => s.id == scene?.id && !s.hidden)
          .firstOrNull;
      editorId = next.program?.editors
          .where((e) => e.id == editorId && !e.hidden)
          .firstOrNull
          ?.id;
      if (next.world == null) worldOpen = false;
      if (next.program != null) rules = false;
      if (next.scenes.isEmpty) graphOpen = false;
      undoSettings = null;
      if (jsonEncode(previous.program?.settings) !=
          jsonEncode(next.program?.settings)) {
        fileRevision++;
      }
      feedback = '';
      confirm = false;
    });
  }

  ProgramState? undoSettings;
  int fileRevision = 0;
  String feedback = '';
  late bool hasTemplates = widget.designer.templates().isNotEmpty;
  Timer? pending;

  void _refresh(VoidCallback change) => setState(change);

  void _edit(VoidCallback change) {
    pending?.cancel();
    setState(() {
      change();
      feedback = '';
      confirm = false;
    });
    pending = Timer(const Duration(milliseconds: 400), () {
      _flush();
      setState(() {});
    });
  }

  bool _flush() {
    if (!_saveFile()) return false;
    if (pending == null) return !conflict;
    pending!.cancel();
    pending = null;
    conflict = !widget.save(project!);
    return !conflict;
  }

  @override
  void dispose() {
    _flush();
    fileChanges?.cancel();
    reloadFiles?.cancel();
    _trials.cancel();
    widget.designer.attach(null);
    super.dispose();
  }

  void _select(GameProject next) {
    if (!_flush()) return;
    widget.select(next.id);
    setState(() {
      recentlyUsed
        ..remove(next.id)
        ..insert(0, next.id);
      project = next;
      nodePage = NodeWorkshopPage.create;
      nodeFocusId = null;
      _nodeSession = next.nodeEngine != null ? GameNodeSession(next) : null;
      checking = artOpen = false;
      artFocus = null;
      editorId = null;
      creating = graphOpen = showScenes = revealed = settingsOpen = drawerOpen =
          false;
      document = null;
      undoSettings = null;
      scene = null;
      feedback = '';
      rules = worldOpen = notes = confirm = false;
      _watchProject();
    });
  }

  void _new() {
    if (!_flush()) return;
    final draft = GameNodeSamples.blankNodeProject(
      '${context.l10n.wlNewAdventure} ${projects.length + 1}',
    );
    _insert(draft);
  }

  void _insert(GameProject draft) {
    if (!widget.save(draft)) return;
    projects.insert(0, draft);
    _select(draft);
  }

  void _show(
    GameScene? target, {
    bool private = false,
    String? editor,
    File? doc,
    bool mechanics = false,
    bool world = false,
    bool settings = false,
    bool graph = false,
    bool art = false,
  }) {
    if (!_saveFile() || (art && !_flush())) return;
    setState(() {
      graphOpen = graph;
      checking = false;
      artOpen = art;
      if (art) {
        artFocus ??= widget.art!
            .read()
            .where((j) => j.project == project!.id)
            .firstOrNull
            ?.id;
      }
      settingsOpen = settings;
      drawerOpen = false;
      scene = graph ? target ?? project!.scene(project!.entry) : target;
      if (!graph && target != null && project!.scenes.contains(target)) {
        showScenes = true;
      }
      editorId = editor;
      document = doc;
      rules = mechanics;
      worldOpen = world;
      notes = private;
      confirm = false;
    });
  }

  Future<void> _share() async {
    final p = project!, l = context.l10n;
    if (!_flush() || !p.playable) {
      setState(() => feedback = conflict ? l.gwConflict : l.gwShareCheck);
      return;
    }
    final done = await widget.share(p);
    if (mounted && done && project == p) {
      setState(() => feedback = l.gwShareDone);
    }
  }

  String _publishLabel(GameProject p) {
    final l = context.l10n;
    return widget.isGameListed(p.id) ? l.gwPublish : l.gwPublishNew;
  }

  void _launch(bool release, {bool restart = false, String? startAt}) {
    final p = project!, l = context.l10n;
    if (!release && p.nodeEngine != null) {
      final session = _ensureNodeSession(p);
      if (restart) {
        switch (p.nodeEngine!.genre) {
          case GameGenrePreset.gal:
          case GameGenrePreset.custom:
            session.galRestart();
          case GameGenrePreset.slg:
            session.slgReset();
          case GameGenrePreset.avg:
            session.avgReset();
          case GameGenrePreset.trpg:
            session.trpgReset();
        }
      } else if (startAt != null && startAt.isNotEmpty) {
        session.galStartAt(startAt);
      }
      _openNodePage(NodeWorkshopPage.play);
      return;
    }
    if (!release && p.worldOnly && _flush()) {
      showWorldTest(
        context,
        p.world!,
        widget.shelf?.recent(),
        _edit,
        rehearsal: true,
        opening: p.description,
      );
      return;
    }
    if (!release && !restart && startAt == null && _flush()) {
      final last = widget.trials.all(p.id).firstOrNull;
      if (last != null) {
        final t = widget.trials.load(p.id, last.id)!;
        if (!t.finished) {
          _openTrial(t);
          return;
        }
      }
    }
    if (!_flush() || !p.playable) {
      setState(() => feedback = conflict ? l.gwConflict : l.gwProblem);
      return;
    }
    if (release) {
      final work = widget.publish(p);
      if (work == null) {
        setState(() => feedback = l.onlineGallery_imageUnavailable);
        return;
      }
      setState(() => feedback = '${l.gwReleased} · v${work.edition}');
    } else {
      final t = GameTrial.start(p, scene: startAt);
      widget.trials.save(t);
      _openTrial(t);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = project;
    if (p == null || creating) {
      return _DesignStart(
        key: _start,
        port: widget.designer,
        recover: recycled.isEmpty ? null : _recovery,
        artwork: widget.artwork,
        back: p == null ? null : () => setState(() => creating = false),
        blank: _new,
        importFile: _importProgram,
        start: _beginDesign,
        example: _insert,
      );
    }
    final player = preview;
    return ColoredBox(
      color: context.ui.page,
      child: _split(
        p,
        player == null
            ? _workbench(p)
            : ScenePlayer(
                key: ObjectKey(player),
                session: player.run,
                trial: player,
                trials: widget.trials,
                onContact: (feedback) {
                  setState(() => designerOpen = true);
                  widget.trials.contact(player, feedback);
                },
                sounds: widget.sounds,
                surface: widget.surface,
                orbit: widget.orbit,
                artwork: widget.artwork,
                besideDesigner: designerOpen,
                designerToggle: () =>
                    setState(() => designerOpen = !designerOpen),
                onExit: () => setState(() => preview = null),
              ),
      ),
    );
  }

  void _addPage(GameProject p, {bool panel = false}) {
    final l = context.l10n;
    late GameScene added;
    _edit(
      () => added = panel
          ? p.addPanel('${l.gwPanel} ${p.panels.length + 1}')
          : p.addScene('${l.gwScene} ${p.scenes.length + 1}'),
    );
    _show(added);
  }

  bool _firstPage(GameProject p) =>
      p.program == null && p.pages.isEmpty && !p.playable;

  bool _emptyProject(GameProject p) =>
      _firstPage(p) &&
      p.world == null &&
      p.direction == null &&
      p.documents.isEmpty &&
      p.artworkIds.isEmpty &&
      !_hasRules(p);

  bool _hasRules(GameProject p) =>
      p.stats.isNotEmpty || p.usesTime || rules || p.pages.isNotEmpty;

  List<UiMenuItem> _newPageItems(GameProject p) {
    final l = context.l10n;
    return [
      if (p.world == null)
        UiMenuItem(
          glyph: UiGlyphs.globe,
          label: l.gwWorld,
          onTap: () => _addWorld(p),
        ),
      if (p.program != null) ..._templateItems(p),
      if (p.program == null) ...[
        UiMenuItem(
          glyph: UiGlyphs.branch,
          label: l.gwAddScene,
          onTap: () => _addPage(p),
        ),
        UiMenuItem(
          glyph: UiGlyphs.panel,
          label: l.gwNewPanel,
          onTap: () => _addPage(p, panel: true),
        ),
        if (hasTemplates)
          UiMenuItem(
            glyph: UiGlyphs.layers,
            label: l.gwChooseTemplate,
            onTap: () => _fromTemplate(p),
          ),
        if (!_hasRules(p))
          UiMenuItem(
            glyph: UiGlyphs.wrench,
            label: l.gwRules,
            onTap: () => _show(null, mechanics: true),
          ),
      ],
    ];
  }

  List<Widget> _pages(GameProject p) {
    final c = context.ui, l = context.l10n;
    final additions = _newPageItems(p);
    final hidden = _hiddenItems(p);
    final canOrder =
        p.pages.isNotEmpty || p.program?.editors.isNotEmpty == true;

    Widget page(
      String glyph,
      String title,
      bool selected,
      VoidCallback tap, {
      Widget? action,
    }) {
      final main = UiPressable(
        onTap: tap,
        builder: (_, hover) => Container(
          padding: const EdgeInsets.only(left: 10, top: 8, bottom: 8, right: 8),
          decoration: BoxDecoration(
            color: selected
                ? c.control
                : hover
                ? c.hover
                : null,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            spacing: 10,
            children: [
              UiGlyph(glyph, size: 15, color: selected ? c.ink : c.muted),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    13,
                    color: glyph == UiGlyphs.plus && !selected
                        ? c.muted
                        : c.ink,
                    weight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      if (action == null) return main;
      return Row(
        children: [
          Expanded(child: main),
          action,
        ],
      );
    }

    final scenes = {
      for (final scene in p.scenes)
        if (!scene.hidden) 'scene:${scene.id}': scene,
    };
    final items = <String, Widget>{
      if (!blind) ...{
        if (p.world != null)
          'world': page(
            UiGlyphs.globe,
            l.gwWorld,
            worldOpen,
            () => _show(null, world: true),
          ),
        if (p.program case final program?) ...{
          for (final item in program.editors)
            if (!item.hidden) 'editor:${item.id}': _pageRow(p, item),
        } else ...{
          if (p.scenes.isNotEmpty)
            'plot': page(
              UiGlyphs.branch,
              l.gwPlot,
              graphOpen,
              () => _show(null, graph: true),
              action: scenes.isEmpty
                  ? null
                  : Semantics(
                      expanded: showScenes,
                      child: UiIconBox(
                        glyph: showScenes
                            ? UiGlyphs.chevronDown
                            : UiGlyphs.chevronRight,
                        glyphSize: 13,
                        tooltip: l.gwScenes,
                        onTap: () => _refresh(() => showScenes = !showScenes),
                      ),
                    ),
            ),
          if (_hasRules(p))
            'rules': page(
              UiGlyphs.wrench,
              l.gwRules,
              rules,
              () => _show(null, mechanics: true),
            ),
          for (final panel in p.panels)
            if (!panel.hidden) 'panel:${panel.id}': _pageRow(p, panel),
        },
      },
    };
    return [
      if (canOrder ||
          !overview ||
          p.program != null ||
          p.direction != null ||
          p.world != null)
        page(UiGlyphs.grid, l.gwIntro, overview, () => _show(null)),
      if (p.spoilerFree)
        page(
          blind ? UiGlyphs.eye : UiGlyphs.eyeOff,
          blind ? l.gwReveal : l.gwConceal,
          false,
          () {
            if (!_saveFile()) return;
            revealed = !revealed;
            _show(null);
            _watchProject();
          },
        ),
      if (!blind) ...[
        ..._orderedPages(
          p,
          items,
          children: showScenes
              ? _orderedPages(p, {
                  for (final entry in scenes.entries)
                    entry.key: _pageRow(p, entry.value, minor: true),
                }, minor: true)
              : const [],
        ),
        if (hidden.isNotEmpty)
          UiAnchoredMenu(
            trigger: (open) =>
                page(UiGlyphs.eyeOff, l.gwHiddenPages, false, open),
            items: hidden,
          ),
        if (additions.isNotEmpty && !(overview && _firstPage(p)))
          if (additions.length == 1)
            page(
              UiGlyphs.plus,
              additions.single.label,
              false,
              additions.single.onTap,
            )
          else
            UiAnchoredMenu(
              trigger: (open) =>
                  page(UiGlyphs.plus, l.gwBlankPage, false, open),
              items: additions,
            ),
      ],
    ];
  }

  void _addWorld(GameProject p) {
    _edit(() => p.world = GameWorld());
    _show(null, world: true);
  }

  Widget _editor(GameProject p) {
    final c = context.ui, l = context.l10n;
    final s = scene;
    if (checking) {
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: ListView(
            padding: EdgeInsets.all(
              MediaQuery.sizeOf(context).width < 745 ? 16 : 32,
            ),
            children: [
              ValueListenableBuilder(
                valueListenable: widget.designer.team(p.id).meter,
                builder: (_, m, _) => _TrialReport(
                  key: ValueKey((p.id, p.revision)),
                  desk: widget.trials,
                  project: p,
                  blind: blind,
                  allowance: m.remaining,
                  close: () => setState(() => checking = false),
                  open: (page) => _show(page),
                  replay: _openTrial,
                  past: () => _past(p),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (artOpen) {
      return ArtWorkspace(
        key: ValueKey(p.id),
        desk: widget.art!,
        project: p.id,
        source: p,
        focus: artFocus,
        onSelect: (id) => artFocus = id,
        openAudio: widget.sounds == null
            ? null
            : (s) => editSceneSounds(context, s, widget.sounds!, _edit),
      );
    }
    if (authoring && !blind) return _authorPage(p);
    if (!blind && document != null) return _openFile(p, document!);
    if (overview && !blind && _emptyProject(p)) return _blankIntro(p);
    final compact = MediaQuery.sizeOf(context).width < 700;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: overview || graphOpen ? 1130 : 1020,
        ),
        child: ListView(
          key: ValueKey((
            p.id,
            graphOpen ? null : s?.id,
            notes,
            document?.path,
            rules,
            worldOpen,
            graphOpen,
            settingsOpen,
            fileRevision,
          )),
          padding: EdgeInsets.symmetric(
            vertical: compact ? 16 : 28,
            horizontal: compact ? 16 : 38,
          ),
          children: [
            if (conflict || feedback.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(
                  conflict ? l.gwConflict : feedback,
                  style: UiText.sans(
                    13,
                    color: conflict || feedback == l.gwProblem
                        ? c.error
                        : c.muted,
                  ),
                ),
              ),
            if (graphOpen && p.scenes.isNotEmpty && !blind)
              ..._plot(p, s ?? p.scene(p.entry) ?? p.scenes.first)
            else if (settingsOpen)
              ..._settingsPage(p)
            else if (blind || overview)
              ..._overview(p)
            else if (worldOpen)
              WorldDesk(
                world: p.world!,
                title: p.title,
                shelf: widget.shelf,
                change: _edit,
                banner: p.jacket['banner'],
                pictures: p.artworkIds.toSet(),
                artwork: widget.artwork,
                attach: widget.attach,
              )
            else if (rules)
              ..._ruleList(p)
            else if (notes) ...[
              _label(l.gwMemo),
              _paragraph(
                value: p.notes,
                hint: l.gwMemo,
                write: (text) => _edit(() => p.notes = text),
              ),
            ] else if (s != null)
              ..._sceneEditor(p, s),
          ],
        ),
      ),
    );
  }

  Widget _label(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Text(
      title,
      style: UiText.sans(13, color: context.ui.muted, weight: FontWeight.w500),
    ),
  );
}

StudioTextField _paragraph({
  required String value,
  required String hint,
  required ValueChanged<String> write,
}) => StudioTextField(
  initialValue: value,
  hint: hint,
  minLines: 5,
  maxLines: 14,
  onChanged: write,
);
