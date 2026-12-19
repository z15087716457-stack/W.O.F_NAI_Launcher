import 'dart:math' as math;
import 'package:uuid/uuid.dart';
import 'dart:ui' show ImageFilter, ImageByteFormat;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import '../kit/ui_studio_dialog.dart';
import 'trial_desk.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/game_project.dart';
import '../../../data/models/orbit_style.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../../themes/presets/geist_theme.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_inputs.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_text.dart';
import '../kit/ui_slider.dart';
import '../work_library/jacket.dart';
import 'orbit_map.dart';
import 'program_surface.dart';
import 'visit_tree.dart';
import 'visit_routes.dart';
import 'stage_picture.dart';
import 'game_sounds.dart';
import 'node_asset_views.dart';
import 'node_stage_runtime.dart';
import 'rule_detail.dart';
import 'panel_mark.dart';

part 'player_panels.dart';
part 'action_box.dart';
part 'player_pause.dart';
part 'story_stage.dart';
part 'trial_controls.dart';
part 'scene_atlas.dart';

enum GameEntry { play, map, album }

/// Shared player for a scene-page preview and a pinned playthrough.
class ScenePlayer extends StatefulWidget {
  const ScenePlayer({
    super.key,
    this.orbit,
    this.entry = GameEntry.play,
    this.onEnter,
    required this.session,
    this.trial,
    this.trials,
    this.onContact,
    required this.artwork,
    required this.onExit,
    this.advance,
    this.adjustPanel,
    this.advanceProgram,
    required this.surface,
    this.readLayout,
    this.saveLayout,
    this.annotate,
    this.branchLabel,
    this.sounds,
    this.designerToggle,
    this.besideDesigner = false,
  });
  final VoidCallback? designerToggle;
  final bool besideDesigner;
  final OrbitActions? orbit;
  final String? branchLabel;
  bool get branch => branchLabel != null;
  final GameSounds? sounds;
  final ProgramSurface surface;
  final GameSession Function(GameSession, int, ProgramChange)? advanceProgram;
  final int? Function(String)? readLayout;
  final void Function(String, int)? saveLayout;
  final GameEntry entry;
  final ValueChanged<GameSession>? onEnter;
  final GameSession session;
  final GameTrial? trial;
  final TrialDesk? trials;
  final ValueChanged<bool>? onContact;
  final ImageProvider Function(String) artwork;
  final VoidCallback onExit;
  final AdvanceChoice? advance;
  final GameSession Function(GameSession, int, PanelValue)? adjustPanel;
  final GameSession Function(String, int, String, {bool route})? annotate;
  @override
  State<ScenePlayer> createState() => _ScenePlayerState();
}

class _ScenePlayerState extends State<ScenePlayer> {
  late GameSession run = widget.session;
  final _capture = GlobalKey(), _viewport = GlobalKey();
  bool selecting = false;
  bool submittedFeedback = false;
  Offset? start;
  Rect? region;
  List<({String id, Rect rect})> targets = const [];
  bool get frozen =>
      selecting ||
      (widget.trial != null && widget.trial!.owner != TrialOwner.author);
  late int cursor = run.head;
  late bool surveying = widget.entry != GameEntry.play;
  late bool history = widget.entry != GameEntry.play;
  late bool reading = widget.readLayout?.call('reader') == 1;
  bool get immersive => !reading && run.at(cursor).illustrated;
  late bool entering = run.entering;
  late PanelLayout layout = PanelLayout
      .values[widget.readLayout?.call('mode') ?? run.project.layout.index];
  late Size panelSize = Size(_read('width', 340), _read('height', 360));
  late double opacity = _read('opacity', 100) / 100;
  late Offset? position = widget.readLayout?.call('x') == null
      ? null
      : Offset(_read('x', 0), _read('y', 0));
  bool adjustments = false, paused = false;
  int surfaceRevision = 0;
  String? expandedPanel;
  GameNodeSession? _nodeRun;
  bool _nodeWorldlineOpen = false;
  final marks = <String, PanelMark>{};
  void _update(VoidCallback change) => setState(change);
  double _read(String option, int fallback) =>
      (widget.readLayout?.call(option) ?? fallback).toDouble();
  void _remember() {
    final save = widget.saveLayout;
    if (save == null) return;
    save('width', panelSize.width.round());
    save('height', panelSize.height.round());
    save('opacity', (opacity * 100).round());
    if (position case final pos?) {
      save('x', pos.dx.round());
      save('y', pos.dy.round());
    }
  }

  void _place(PanelLayout mode) {
    widget.saveLayout?.call('mode', mode.index);
    setState(() {
      layout = mode;
      expandedPanel = null;
      adjustments = false;
    });
  }

  String? _memo;
  int? _inspect, _pinned;
  late bool _album = widget.entry == GameEntry.album;
  bool _marked = false, _labels = true;
  String _find = '';
  int get _point => _inspect ?? cursor;

  void _saveMemo() {
    final note = _memo;
    _memo = null;
    if (note == null || run.visit(_point).note == note.trim()) return;
    run = widget.annotate!(run.id, _point, note);
  }

  void _toggle() {
    _saveMemo();
    if (surveying) return widget.onExit();
    entering = false;
    setState(() {
      history = !history;
      _pinned = _inspect = null;
      _album = _marked = false;
      _find = '';
    });
  }

  @override
  void dispose() {
    _saveMemo();
    super.dispose();
  }

  bool get preview => run.id.isEmpty && !widget.branch;

  Iterable<GameScene> get activePanels => run.panelsAt(cursor);

  void _adjust(PanelValue input) {
    if (widget.trial != null) {
      _step({
        'id': 'dial:${input.panel}',
        'fields': {'value': '${input.value}'},
      }, false);
      return;
    }
    final next =
        widget.adjustPanel?.call(run, cursor, input) ??
        run.adjust(cursor, input, (_, _, _) => run.visits.length);
    if (identical(next, run)) return;
    setState(() {
      run = next;
      cursor = next.head;
      entering = false;
    });
  }

  void _choose(int node, int index, {int quantity = 1}) {
    if (cursor != node || history) return;
    if (widget.trial != null) {
      _step({
        'id': '$index',
        if (quantity > 1) 'quantity': quantity,
      }, run.options(cursor)[index].target.isNotEmpty);
      return;
    }
    setState(() {
      final previous = run;
      run = preview
          ? run.follow(
              cursor,
              index,
              (_, _, _) => run.visits.length,
              quantity: quantity,
            )
          : widget.advance!(
              run,
              cursor,
              index,
              quantity: quantity,
              request: const Uuid().v4(),
            );
      entering =
          run.head != previous.head &&
          previous.options(cursor)[index].target.isNotEmpty;
      if (run.visit(run.head).scene != previous.visit(cursor).scene) {
        expandedPanel = null;
      }
      cursor = run.head;
      history = false;
    });
  }

  Widget _status(
    GameFrame frame, {
    GameScene? panel,
    bool inline = false,
    bool showTime = true,
  }) {
    final c = context.ui;
    final project = run.project;
    final stats = project.stats.where(
      (s) =>
          !s.hidden &&
          (panel != null
              ? panel.control != s.id
              : !project.panels.any((page) => page.control == s.id)) &&
          (panel != null
              ? panel.fields.contains(s.id)
              : !inline ||
                    !activePanels.any((page) => page.fields.contains(s.id))),
    );
    final showClock = showTime && panel == null && project.usesTime;
    final onImage = panel == null && immersive;
    if (stats.isEmpty && !showClock && (panel != null || frame.rolls.isEmpty)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Wrap(
        spacing: 24,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (showClock)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                UiGlyph(UiGlyphs.clock, size: 14, color: c.goldInk),
                Text(
                  gameClock(frame.minute),
                  style: UiText.mono(13, color: c.goldInk),
                ),
              ],
            ),
          for (final stat in stats)
            Text.rich(
              TextSpan(
                text: '${stat.name}   ',
                style: UiText.sans(
                  13,
                  color: onImage ? Colors.white70 : c.muted,
                ),
                children: [
                  TextSpan(
                    text: stat.show(frame.values[stat.id]!),
                    style: UiText.mono(14, color: onImage ? _paperInk : c.ink),
                  ),
                ],
              ),
            ),
          if (panel == null && frame.rolls.isNotEmpty)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                UiGlyph(
                  UiGlyphs.dice,
                  color: onImage ? _goldInk : c.muted,
                  size: 14,
                ),
                Flexible(
                  child: Text(
                    frame.rolls.join(' · '),
                    style: UiText.mono(13, color: onImage ? _paperInk : c.ink),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _option(int node, int i, SceneChoice choice, {bool stage = false}) {
    final c = context.ui, l = context.l10n;
    final block = run.evaluate(node, i).blocked;
    final detail = ruleDetail(run.project, choice.rule);
    final reason = block == null
        ? null
        : block.stat.hidden
        ? l.gwLocked
        : '${block.stat.name} ${block.below ? "≥" : "≤"} ${block.limit}';
    final active = block == null;
    final muted = stage ? Colors.white60 : c.muted;
    final accent = stage ? _goldInk : c.accent;
    return UiPressable(
      key: ValueKey('game-choice-$i'),
      onTap: !active
          ? null
          : choice.batch
          ? () => _openActions(node, direct: i)
          : () => _choose(node, i),
      mouseCursor: active ? SystemMouseCursors.click : SystemMouseCursors.basic,
      builder: (ctx, hover) => Container(
        margin: stage ? const EdgeInsets.only(top: 9) : null,
        decoration: stage
            ? BoxDecoration(
                color: Colors.white.withValues(
                  alpha: hover
                      ? .13
                      : active
                      ? .063
                      : .016,
                ),
                border: Border.all(
                  color: hover
                      ? accent
                      : active
                      ? Colors.white24
                      : Colors.white12,
                ),
                borderRadius: BorderRadius.circular(10),
              )
            : BoxDecoration(
                border: Border(top: BorderSide(color: c.line)),
                color: active && hover ? c.hover : null,
              ),
        padding: EdgeInsets.symmetric(
          vertical: stage ? 13 : 16,
          horizontal: stage ? 15 : 10,
        ),
        child: Row(
          spacing: 16,
          children: [
            if (choice.art case final art?)
              ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: Image(
                  image: widget.artwork(art),
                  width: 56,
                  height: 56,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      UiGlyph(UiGlyphs.image, color: c.faint),
                ),
              )
            else
              Text(
                (i + 1).toString().padLeft(2, '0'),
                style: UiText.mono(
                  12,
                  color: stage
                      ? active
                            ? accent
                            : muted
                      : c.faint,
                ),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(
                    choice.label,
                    style: UiText.sans(
                      stage ? 14 : 15,
                      color: !active
                          ? muted
                          : hover
                          ? accent
                          : stage
                          ? _paperInk
                          : c.ink,
                    ),
                  ),
                  if (reason != null || detail.isNotEmpty)
                    Text(
                      reason ?? detail,
                      style: UiText.sans(
                        12,
                        color: active
                            ? muted
                            : stage
                            ? _goldInk
                            : c.goldInk,
                      ),
                    ),
                ],
              ),
            ),
            if (active)
              UiGlyph(
                stage ? UiGlyphs.chevronRight : UiGlyphs.arrowRight,
                color: hover
                    ? accent
                    : stage
                    ? Colors.white60
                    : c.faint,
                size: 15,
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The library can inspect a save without mounting a game or starting sound.
    if (surveying) {
      return CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _toggle},
        child: Focus(autofocus: true, child: _history()),
      );
    }
    final c = context.ui;
    final node = cursor;
    final scene = run.at(node);
    final frame = run.visit(node).frame;
    void back() {
      if (history) {
        _toggle();
      } else if (expandedPanel != null) {
        _update(() => expandedPanel = null);
      } else {
        widget.onExit();
      }
    }

    final stage = CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): back},
      child: Focus(
        autofocus: true,
        child: ColoredBox(
          color: c.page,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (immersive) ...[
                StagePicture(
                  image: widget.artwork,
                  backdrop: scene.art,
                  portrait: scene.portrait,
                  expression: scene.expression,
                  cover: true,
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xa0000000),
                        Color(0x08000000),
                        Color(0x20000000),
                        Color(0x9a000000),
                      ],
                      stops: [0, .27, .55, 1],
                    ),
                  ),
                ),
              ],
              Column(
                children: [
                  _toolbar(scene, back),
                  Expanded(
                    child: Stack(
                      key: _viewport,
                      fit: StackFit.expand,
                      children: [
                        if (run.project.nodeEngine != null) ...[
                          _buildNodePlayerSurface(c),
                        ] else if (run.project.program case final program?) ...[
                          Offstage(
                            offstage: history,
                            child: ExcludeFocus(
                              excluding: paused || history,
                              child: KeyedSubtree(
                                key: ValueKey(surfaceRevision),
                                child: widget.surface(
                                  script: program.player,
                                  settings: program.settings,
                                  state: frame.custom!,
                                  trial: widget.trial == null
                                      ? null
                                      : (
                                          view: widget.trial!.view,
                                          targets: (items) => targets = items,
                                          act: _pageStep,
                                        ),
                                  commit: (change) {
                                    if (!mounted ||
                                        history ||
                                        paused ||
                                        cursor != node) {
                                      return false;
                                    }
                                    final next = preview
                                        ? run.perform(
                                            node,
                                            change,
                                            (_, _, _) => run.visits.length,
                                          )
                                        : widget.advanceProgram!(
                                            run,
                                            node,
                                            change,
                                          );
                                    if (!identical(
                                      next.visit(next.head).frame.custom,
                                      change.state,
                                    )) {
                                      return false;
                                    }
                                    setState(() {
                                      run = next;
                                      cursor = next.head;
                                    });
                                    return true;
                                  },
                                ),
                              ),
                            ),
                          ),
                        ] else
                          _withPanels(
                            (inline) => _adventure(scene, frame, inline),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (history) _history(),
            ],
          ),
        ),
      ),
    );
    return widget.trial == null ? stage : _frame(stage);
  }

  Widget _buildNodePlayerSurface(UiColors c) {
    final session = _nodeRun ??= GameNodeSession(run.project);
    if (_nodeWorldlineOpen) {
      return NodeWorldlinesView(
        session: session,
        orbit: widget.orbit,
        onMutate: () => setState(() {}),
        onReturnToDesk: () => setState(() => _nodeWorldlineOpen = false),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(14),
      child: NodeLiveRuntimeSurface(
        session: session,
        artwork: widget.artwork,
        onChanged: () => setState(() {}),
        onOpenWorldline: () => setState(() => _nodeWorldlineOpen = true),
      ),
    );
  }
}
