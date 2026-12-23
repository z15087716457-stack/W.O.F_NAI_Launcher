import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/rp_project.dart';
import '../../../data/models/text_studio/text_narrative_stage_parser.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../data/models/text_studio/scene_html_sanitizer.dart';
import '../../../l10n/app_localizations.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../agent/agent_glyphs.dart';
import '../agent/agent_mark.dart';
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_slider.dart';
import '../kit/ui_progress.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import '../text_studio/text_studio_widgets.dart';
import '../text_studio/text_studio_canvas_fx.dart';
import '../text_studio/text_studio_visual_stage.dart';
import '../text_studio/text_studio_stage_ui.dart';
import '../text_studio/sound_labels.dart';
import '../text_studio/stage_world.dart';
import '../text_studio/stage_player.dart';

part 'rp_direction.dart';
part 'rp_equipment.dart';
part 'rp_stage.dart';
part 'rp_versions.dart';
part 'rp_rules.dart';
part 'rp_simulator.dart';

typedef RpSource = ({
  String name,
  String group,
  Future<void> Function(RpProject) apply,
});
typedef RpDocument = ({RpProject project, int revision});

class RpWorkshop extends StatefulWidget {
  const RpWorkshop({
    super.key,
    required this.initial,
    required this.list,
    required this.read,
    required this.save,
    required this.testRender,
    required this.preview,
    this.simulate,
    required this.bindStage,
    required this.versions,
    required this.past,
    required this.mediaSize,
    required this.publish,
    required this.image,
    required this.pickImage,
    this.importWorld,
    required this.pickAudio,
    this.pickComponent,
    required this.sources,
    required this.trial,
    required this.legacy,
    required this.library,
    required this.sound,
    required this.stop,
    required this.templates,
    required this.fromTemplate,
    required this.prefs,
    required this.published,
    required this.art,
    required this.workId,
    this.designerSidebar,
    this.designerButton,
    this.attachDesigner,
  });
  final Map<String, String> Function(RpProject, int, String, RpMap, String)
  preview;
  final List<RpRevision> Function(String, int) versions;
  final RpProject? Function(String, int) past;
  final int Function(String) mediaSize;
  final void Function(Widget Function(RpProject, int, int, RpRun)? stage)
  bindStage;
  final RpMap Function(RpProject, RpMap)? simulate;
  final Future<RpMap> Function(RpProject, RpMap) testRender;
  final RpDocument initial;
  final List<({String id, String title, int revision})> Function() list;
  final RpDocument? Function(String id) read;
  final int? Function(RpProject doc, int revision) save;
  final Future<int> Function(RpProject, int) publish;
  final ImageProvider Function(String) image;
  final Future<String?> Function(String label) pickImage;
  final Future<String> Function(String world)? importWorld;
  final Future<TextCustomAudioEntry?> Function() pickAudio;
  final Future<List<int>?> Function(String mime)? pickComponent;
  final List<RpSource> sources;
  final Future<void> Function(RpProject, int) trial;
  final VoidCallback legacy, library, stop;
  final void Function(RpProject, String, RpBeat?) sound;
  final List<TextScenarioTemplate> templates;
  final Future<RpProject> Function(TextScenarioTemplate) fromTemplate;
  final TextReadingPrefs prefs;
  final bool Function(String) published;
  final Future<String?> Function(RpProject) art;
  final ValueChanged<String> workId;
  final Widget Function(String docId, VoidCallback close)? designerSidebar;
  final Widget Function(String docId, bool expanded, VoidCallback onPressed)?
  designerButton;
  final void Function(RpDraftBinding?)? attachDesigner;

  @override
  State<RpWorkshop> createState() => _RpWorkshopState();
}

enum _Page {
  lines,
  cast,
  stage,
  panels,
  info,
  versions,
  media,
  rules,
  opening,
  inspect,
}

typedef _Frame = ({String doc, int opening, int index});

class _RpWorkshopState extends State<RpWorkshop> {
  late RpProject doc = widget.initial.project;
  late int revision = widget.initial.revision;
  late int opening = doc.defaultOpening;
  int historyLimit = 30;
  String resourceSearch = '', sampleAction = '', previewRole = 'gm';
  String ruleSection = 'states';
  RpMap trialState = {};
  int index = 0;
  int epoch = 0;
  int? replaying;
  int cueMillis = 0;
  final cueTimers = <Timer>[];
  void cancelCues() {
    for (final timer in cueTimers) {
      timer.cancel();
    }
    cueTimers.clear();
  }

  int? released;
  bool? tools;
  String? actorId;
  String? error;
  bool busy = false,
      dirty = false,
      conflict = false,
      playerView = false,
      designerOpen = false;
  double designerWidth = 422;
  _Page page = _Page.lines;
  Timer? debounce, playTimer;
  final undo = <_Frame>[], redo = <_Frame>[];
  final scroll = ScrollController();
  late final VoidCallback stopSound = widget.stop;
  AppLocalizations get l => context.l10n;
  UiColors get c => context.ui;
  List<RpBeat> get lines => doc.openings[opening].lines;
  RpBeat get line => lines[index];
  _Frame get frame => (doc: doc.encode(), opening: opening, index: index);
  String? editGroup;
  DateTime lastEdit = DateTime(0);

  @override
  void initState() {
    super.initState();
    _bindDesigner();
  }

  @override
  void didUpdateWidget(covariant RpWorkshop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachDesigner != widget.attachDesigner) {
      oldWidget.attachDesigner?.call(null);
      _bindDesigner();
    }
  }

  void _bindDesigner() {
    widget.bindStage(
      (d, i, b, r) => stage(false, preview: d, entry: i, beat: b, run: r),
    );
    widget.attachDesigner?.call((
      flush: (id) {
        if (id != doc.id) return true;
        if (!dirty) return true;
        return flush();
      },
      focus: (id) =>
          id != doc.id ? null : '${page.name}/opening:$opening/beat:$index',
      current: (id) => id != doc.id
          ? null
          : (project: RpProject.decode(doc.encode()), revision: revision),
      replace: _applyExternalEdit,
    ));
  }

  void _applyExternalEdit(RpProject next, int nextRevision) {
    if (!mounted || next.id != doc.id) return;
    debounce?.cancel();
    halt();
    undo.add(frame);
    if (undo.length > 80) undo.removeAt(0);
    redo.clear();
    setState(() {
      doc = next;
      revision = nextRevision;
      opening = opening.clamp(0, doc.openings.length - 1);
      index = index.clamp(0, doc.openings[opening].lines.length - 1);
      if (actorId != null && !doc.actors.any((a) => a.id == actorId)) {
        actorId = null;
      }
      epoch++;
      dirty = false;
      conflict = false;
      released = null;
      error = null;
      editGroup = null;
    });
    widget.workId(doc.id);
  }

  @override
  void dispose() {
    widget.attachDesigner?.call(null);
    widget.bindStage(null);
    debounce?.cancel();
    playTimer?.cancel();
    cancelCues();
    if (dirty) {
      try {
        if (conflict || widget.save(doc, revision) == null) {
          widget.save(copyProject(), 0);
        }
      } on Object catch (e, stack) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: e, stack: stack),
        );
      }
    }
    scheduleMicrotask(stopSound);
    scroll.dispose();
    super.dispose();
  }

  void refresh(VoidCallback action) => setState(action);

  void change(VoidCallback action, {String? group}) {
    final now = DateTime.now();
    if (group == null ||
        editGroup != group ||
        now.difference(lastEdit).inMilliseconds > 750) {
      undo.add(frame);
      if (undo.length > 80) undo.removeAt(0);
    }
    editGroup = group;
    lastEdit = now;
    redo.clear();
    halt();
    setState(action);
    modified();
  }

  void modified() {
    released = null;
    dirty = true;
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 450), flush);
  }

  void restore(bool back) {
    final source = back ? undo : redo;
    if (source.isEmpty) return;
    halt();
    (back ? redo : undo).add(frame);
    final item = source.removeLast();
    setState(() {
      doc = RpProject.decode(item.doc);
      opening = item.opening;
      index = item.index;
      epoch++;
      editGroup = null;
    });
    modified();
  }

  bool flush() {
    debounce?.cancel();
    if (!dirty && revision != 0) return true;
    try {
      final saved = widget.save(doc, revision);
      if (saved == null) {
        setState(() {
          conflict = true;
          error = l.stageRpConflict;
        });
        return false;
      }
      setState(() {
        dirty = false;
        revision = saved;
        error = null;
        conflict = false;
      });
      widget.workId(doc.id);
      return true;
    } on Object catch (e) {
      setState(() => error = '${l.vibeImport_saveFailed} · $e');
      return false;
    }
  }

  void selectDoc(RpDocument next) {
    halt();
    setState(() {
      doc = next.project;
      trialState = {};
      resourceSearch = '';
      sampleAction = '';
      previewRole = 'gm';
      revision = next.revision;
      opening = doc.defaultOpening;
      index = 0;
      epoch++;
      actorId = null;
      released = null;
      error = null;
      conflict = false;
      undo.clear();
      redo.clear();
      editGroup = null;
      page = _Page.lines;
      dirty = false;
    });
    widget.workId(doc.id);
  }

  void switchTo(RpDocument Function() build) {
    if (dirty && !flush()) return;
    try {
      selectDoc(build());
    } on Object catch (e) {
      setState(() => error = '$e');
    }
  }

  RpProject copyProject() => RpProject.decode(
    jsonEncode((jsonDecode(doc.encode()) as Map)..['id'] = rpId()),
  );
  void saveCopy() {
    selectDoc((project: copyProject(), revision: 0));
    dirty = true;
    flush();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    halt();
    setState(() {
      busy = true;
      if (!conflict) error = null;
    });
    try {
      await action();
    } on Object catch (e) {
      if (mounted) setState(() => error = '${l.rpGameError} · $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool ready() {
    if (doc.title.trim().isEmpty ||
        doc.openings.any((o) => o.lines.every((l) => l.text.trim().isEmpty))) {
      setState(() => error = l.stageRpReady);
      return false;
    }
    if (doc.brokenRefs.isNotEmpty) {
      setState(
        () => error = '${l.stageRpMissing} · ${doc.brokenRefs.join(', ')}',
      );
      return false;
    }
    return flush();
  }

  void publish() {
    if (!ready()) return;
    run(() async {
      final version = await widget.publish(doc, revision);
      if (mounted) setState(() => released = version);
    });
  }

  void trial() {
    if (ready()) run(() => widget.trial(doc, opening));
  }

  void halt() {
    playTimer?.cancel();
    cancelCues();
    widget.stop();
    replaying = null;
  }

  void focusLine(int next) {
    halt();
    setState(() {
      index = next;
      actorId = line['actor'];
      page = _Page.lines;
      editGroup = null;
    });
  }

  void replay(int start) {
    halt();
    void step(int n) {
      if (!mounted) return;
      if (n >= lines.length) {
        setState(halt);
        return;
      }
      setState(() {
        index = n;
        replaying = start;
      });
      widget.sound(doc, doc.script(opening: opening, through: n), lines[n]);
      cancelCues();
      cueMillis = 0;
      final sequence = RpSequence(doc, lines[n]);
      for (final ms
          in sequence.events
              .where((e) => e.ms > 0 && e.op is TextStageVisualOp)
              .map((e) => e.ms)
              .toSet()) {
        cueTimers.add(
          Timer(Duration(milliseconds: ms), () {
            if (mounted && index == n && replaying != null) {
              setState(() => cueMillis = ms);
            }
          }),
        );
      }
      final ms = sequence.duration;
      playTimer = Timer(Duration(milliseconds: ms), () => step(n + 1));
    }

    step(start);
  }

  void showPage(_Page next) {
    if (next == _Page.versions && dirty && !flush()) return;
    setState(() {
      page = next;
      tools = true;
      playerView = false;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Widget icon(
    String glyph,
    String hint,
    VoidCallback? action, {
    String? key,
    bool hot = false,
  }) => UiIconBox(
    key: key == null ? null : Key('stage-$key'),
    glyph: glyph,
    tooltip: hint,
    onTap: action,
    color: hot ? c.goldInk : null,
  );
  Widget btn(
    String text,
    VoidCallback? action, {
    String? glyph,
    String? key,
    bool primary = false,
    bool ghost = false,
  }) => UiBtn(
    key: key == null ? null : Key('stage-$key'),
    size: UiBtnSize.small,
    tone: primary
        ? UiBtnTone.solid
        : ghost
        ? UiBtnTone.ghost
        : UiBtnTone.normal,
    onTap: action,
    children: [
      if (glyph != null) UiGlyph(glyph, size: 14),
      Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis)),
    ],
  );
  Widget label(String value, {bool title = false}) => Text(
    value,
    style: UiText.sans(
      title ? 13 : 12,
      color: title ? c.ink : c.muted,
      weight: title ? FontWeight.w600 : FontWeight.w400,
    ),
  );
  Widget field(
    String id,
    String caption,
    String value,
    ValueChanged<String> write, {
    int height = 1,
    String? hint,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      if (caption.isNotEmpty) label(caption),
      _EditorText(
        key: ValueKey('$epoch/$id'),
        id: id,
        value: value,
        lines: height,
        hint: hint,
        change: (v) => change(() => write(v), group: id),
      ),
    ],
  );
  Widget select(
    String caption,
    Map<String, String> values,
    String current,
    ValueChanged<String> update, {
    String? key,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      if (caption.isNotEmpty) label(caption),
      StudioSelect<String>(
        key: key == null ? null : Key('stage-$key'),
        compact: true,
        value: values.containsKey(current) ? current : null,
        placeholder: current,
        options: [
          for (final e in values.entries)
            StudioSelectOption(value: e.key, label: e.value),
        ],
        onChanged: update,
      ),
    ],
  );
  Widget toggle(String title, bool enabled, VoidCallback press) => UiPressable(
    onTap: press,
    builder: (_, hover) => Row(
      children: [
        Expanded(child: label(title)),
        UiSwitch(value: enabled, activeColor: c.goldInk),
      ],
    ),
  );
  Widget section(String heading, List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      const SizedBox(height: 2),
      label(heading, title: true),
      ...children,
      Divider(color: c.line, height: 14),
    ],
  );
  void leave(VoidCallback action) {
    if (!dirty || flush()) {
      halt();
      action();
    }
  }

  Widget projects() => UiAnchoredMenu(
    items: [
      UiMenuItem(
        key: const Key('stage-new'),
        glyph: UiGlyphs.plus,
        label: l.stageRpNew,
        onTap: () => switchTo(
          () => (project: RpProject(title: l.stageRpName), revision: 0),
        ),
      ),
      UiMenuItem(
        label: l.stageRpProject,
        glyph: UiGlyphs.pencil,
        onTap: () => showPage(_Page.info),
      ),
      UiMenuItem(label: l.stageRpCopy, glyph: UiGlyphs.copy, onTap: saveCopy),
      UiMenuItem(
        key: const Key('stage-rules'),
        label: l.rpwRules,
        glyph: UiGlyphs.layers,
        onTap: () => showPage(_Page.rules),
      ),
      UiMenuItem(
        key: const Key('stage-inspect'),
        label: l.rpwInspect,
        glyph: UiGlyphs.eye,
        onTap: () => showPage(_Page.inspect),
      ),
      UiMenuItem(
        key: const Key('stage-history'),
        label: l.rpwHistory,
        glyph: UiGlyphs.clock,
        onTap: () => showPage(_Page.versions),
      ),
      UiMenuItem(
        key: const Key('stage-media'),
        label: l.rpwAssets,
        glyph: UiGlyphs.folder,
        onTap: () => showPage(_Page.media),
      ),
      for (final item in widget.list())
        UiMenuItem(
          label: item.title.isEmpty ? l.stageRpName : item.title,
          checked: doc.id == item.id,
          key: Key('stage-doc-${item.id}'),
          onTap: () => switchTo(() => widget.read(item.id)!),
        ),
      UiMenuItem(
        label: l.stageRpLegacy,
        key: const Key('stage-legacy'),
        glyph: UiGlyphs.folder,
        divider: true,
        onTap: () => leave(widget.legacy),
      ),
      UiMenuItem(
        label: l.wlGames,
        glyph: UiGlyphs.book,
        onTap: () => leave(widget.library),
      ),
    ],
    trigger: (open) => UiBtn(
      key: const Key('stage-projects'),
      onTap: open,
      tone: UiBtnTone.ghost,
      children: [
        const UiGlyph(UiGlyphs.clapperboard),
        Flexible(
          child: Text(
            doc.title.trim().isEmpty ? l.stageRpName : doc.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const UiGlyph(UiGlyphs.chevronDown, size: 12),
      ],
    ),
  );

  Widget header() => WindowHeader(
    enabled: !designerOpen,
    dragBackground: true,
    minimumInlineWidth: 648,
    inlineDragWidth: 16,
    decoration: BoxDecoration(
      color: c.page,
      border: Border(bottom: BorderSide(color: c.line)),
    ),
    child: LayoutBuilder(
      builder: (_, b) {
        final tiny = b.maxWidth < 620;
        final release = widget.published(doc.id) ? l.gwPublish : l.gwPublishNew;
        return Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            spacing: 5,
            children: [
              Expanded(
                child: WindowDragArea(
                  panOnly: true,
                  child: Row(
                    spacing: 5,
                    children: [
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 300),
                          child: projects(),
                        ),
                      ),
                      if (!tiny)
                        icon(
                          UiGlyphs.pencil,
                          l.stageRpProject,
                          () => showPage(_Page.info),
                          key: 'info',
                        ),
                      if (b.maxWidth >= 800)
                        Text(
                          dirty || revision == 0 ? '' : l.gwSaved,
                          style: UiText.sans(11, color: c.muted),
                        ),
                    ],
                  ),
                ),
              ),
              icon(
                UiGlyphs.undo,
                l.common_undo,
                undo.isEmpty ? null : () => restore(true),
                key: 'undo',
              ),
              Transform.flip(
                flipX: true,
                child: icon(
                  UiGlyphs.undo,
                  l.common_redo,
                  redo.isEmpty ? null : () => restore(false),
                  key: 'redo',
                ),
              ),
              icon(UiGlyphs.saveAs, l.common_save, flush, key: 'save'),
              if (tiny) ...[
                icon(UiGlyphs.play, l.stageRpTalk, trial, key: 'trial'),
                icon(UiGlyphs.send, release, publish, key: 'publish'),
              ] else ...[
                btn(l.stageRpTalk, trial, glyph: UiGlyphs.play, key: 'trial'),
                btn(
                  release,
                  publish,
                  glyph: UiGlyphs.send,
                  primary: true,
                  key: 'publish',
                ),
              ],
              if (widget.designerSidebar != null)
                widget.designerButton?.call(
                      doc.id,
                      designerOpen,
                      () => setState(() => designerOpen = !designerOpen),
                    ) ??
                    AgentToggleButton(
                      key: const Key('stage-designer-toggle'),
                      expanded: designerOpen,
                      tooltip: l.gwDesign,
                      onPressed: () =>
                          setState(() => designerOpen = !designerOpen),
                    ),
            ],
          ),
        );
      },
    ),
  );

  List<(String, String)> get tabs => [
    (l.stageRpIntro, UiGlyphs.clapperboard),
    (l.stageRpCast, UiGlyphs.user),
    (l.stageRpScene, UiGlyphs.layers),
    (l.stageRpPanels, UiGlyphs.panel),
    (l.stageRpProject, UiGlyphs.pencil),
    (l.rpwHistory, UiGlyphs.clock),
    (l.rpwAssets, UiGlyphs.folder),
    (l.rpwRules, UiGlyphs.layers),
    (l.rpwOpening, UiGlyphs.clapperboard),
    (l.rpwInspect, UiGlyphs.eye),
  ];

  Widget sidebar(double width) => Container(
    width: width,
    color: c.panel,
    child: Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(10, 9, 9, 9),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          child: Row(
            children: [
              for (final t in _Page.values.take(4))
                Expanded(
                  child: Semantics(
                    label: tabs[t.index].$1,
                    selected: t == page,
                    child: Tooltip(
                      message: tabs[t.index].$1,
                      child: UiPressable(
                        key: Key('stage-tab-${t.name}'),
                        onTap: () => showPage(t),
                        builder: (_, hover) => Container(
                          height: 34,
                          decoration: BoxDecoration(
                            color: t == page
                                ? c.goldInk.withValues(alpha: .12)
                                : hover
                                ? c.hover
                                : null,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Center(
                            child: UiGlyph(
                              tabs[t.index].$2,
                              color: t == page ? c.goldInk : c.muted,
                              size: 17,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              icon(
                UiGlyphs.close,
                l.stageRpCloseTools,
                () => setState(() => tools = false),
                key: 'hide',
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            controller: scroll,
            key: ValueKey((page, epoch)),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
            children: [
              Text(
                tabs[page.index].$1,
                style: UiText.sans(16, weight: FontWeight.w600, color: c.ink),
              ),
              const SizedBox(height: 16),
              ...switch (page) {
                _Page.lines => direction(),
                _Page.cast => cast(),
                _Page.stage => stageSettings(),
                _Page.panels => equipment(),
                _Page.info => info(),
                _Page.versions => versions(),
                _Page.media => resources(),
                _Page.rules => ruleEditor(),
                _Page.opening => openingEditor(),
                _Page.inspect => inspection(),
              },
            ],
          ),
        ),
      ],
    ),
  );

  Widget _designerSplit(Widget workbench) {
    final sidebarBuilder = widget.designerSidebar;
    if (sidebarBuilder == null) return workbench;
    return LayoutBuilder(
      builder: (_, box) {
        final overlay = box.maxWidth < 836;
        final maxSide = math.max(340.0, box.maxWidth - 490.0);
        final width = overlay
            ? box.maxWidth.clamp(0.0, 410.0)
            : designerWidth.clamp(340.0, maxSide);
        return Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: EdgeInsets.only(
                right: designerOpen && !overlay ? width : 0,
              ),
              child: workbench,
            ),
            if (designerOpen) ...[
              if (overlay)
                GestureDetector(
                  onTap: () => setState(() => designerOpen = false),
                  child: ColoredBox(color: c.bg.withValues(alpha: .52)),
                ),
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: width,
                child: Container(
                  key: const Key('stage-designer-sidebar'),
                  color: c.page,
                  foregroundDecoration: BoxDecoration(
                    border: Border(left: BorderSide(color: c.line)),
                  ),
                  child: sidebarBuilder(
                    doc.id,
                    () => setState(() => designerOpen = false),
                  ),
                ),
              ),
              if (!overlay)
                Positioned(
                  right: width - 4,
                  top: 0,
                  bottom: 0,
                  width: 8,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragUpdate: (e) => setState(
                        () => designerWidth = (width - e.delta.dx).clamp(
                          340.0,
                          maxSide,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final workbench = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): flush,
        const SingleActivator(LogicalKeyboardKey.escape): () {
          setState(() {
            halt();
            tools = false;
            playerView = false;
          });
        },
      },
      child: Focus(
        autofocus: true,
        child: ColoredBox(
          color: c.page,
          child: Stack(
            children: [
              AbsorbPointer(
                key: const Key('stage-content'),
                absorbing: busy,
                child: Column(
                  children: [
                    header(),
                    if (released != null)
                      Container(
                        color: c.panel,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        child: Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: Text(
                                '${l.gwReleased} · v$released',
                                style: UiText.sans(12, color: c.goldInk),
                              ),
                            ),
                            btn(
                              l.wlGames,
                              () => leave(widget.library),
                              key: 'open-shelf',
                            ),
                            icon(
                              UiGlyphs.close,
                              l.common_close,
                              () => setState(() => released = null),
                            ),
                          ],
                        ),
                      ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Row(
                          children: [
                            Expanded(
                              child: SelectableText(
                                error!,
                                style: UiText.sans(12, color: c.error),
                              ),
                            ),
                            if (conflict) btn(l.stageRpCopy, saveCopy),
                            icon(
                              UiGlyphs.close,
                              l.common_close,
                              () => setState(() => error = null),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (_, b) {
                          final narrow = b.maxWidth < 780;
                          final open = (tools ?? !narrow) && !playerView;
                          final side = math.min(324.0, b.maxWidth);
                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              Row(
                                children: [
                                  Expanded(child: stage(open)),
                                  if (!narrow && open) sidebar(side),
                                ],
                              ),
                              if (narrow && open) ...[
                                GestureDetector(
                                  onTap: () => setState(() => tools = false),
                                  child: ColoredBox(
                                    color: Colors.black.withValues(alpha: .32),
                                  ),
                                ),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: sidebar(side),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              if (busy)
                const Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black12,
                    child: Center(
                      child: SizedBox(width: 128, child: UiProgressBar()),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return _designerSplit(workbench);
  }
}

class _EditorText extends StatefulWidget {
  const _EditorText({
    super.key,
    required this.id,
    required this.value,
    required this.lines,
    required this.change,
    this.hint,
  });
  final String id, value;
  final int lines;
  final String? hint;
  final ValueChanged<String> change;
  @override
  State<_EditorText> createState() => _EditorTextState();
}

class _EditorTextState extends State<_EditorText> {
  late final controller = TextEditingController(text: widget.value);
  @override
  void didUpdateWidget(_EditorText old) {
    super.didUpdateWidget(old);
    if (controller.text != widget.value && widget.value != old.value) {
      controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextStudioInputField(
    key: Key('stage-input-${widget.id}'),
    controller: controller,
    minLines: widget.lines,
    maxLines: widget.lines == 1 ? 1 : widget.lines + 4,
    hint: widget.hint,
    onChanged: widget.change,
  );
}
