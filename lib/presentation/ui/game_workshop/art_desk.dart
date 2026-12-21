import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/models/game_project.dart';
import '../../widgets/common/studio_glass_surface.dart';
import '../gen/gen_format.dart';
import '../gen/gen_parts.dart';
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_canvas_tray_host.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_inputs.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import 'package:flutter/services.dart';
import 'stage_picture.dart';
import 'game_sounds.dart';
import '../work_library/jacket.dart';

part 'art_request_form.dart';
part 'art_tray.dart';

/// Both the workshop and the generation canvas work on the same job IDs.
/// The canvas is deliberately given no ability to modify a project.
class ArtDesk {
  const ArtDesk({
    required this.read,
    required this.image,
    required this.project,
    required this.events,
    required this.create,
    required this.change,
    required this.deliver,
    required this.pick,
    required this.close,
    this.install,
    this.drop,
    this.current,
    this.leave,
  });
  final List<GameArtBrief> Function() read;
  final Stream<String> events;
  final ImageProvider Function(String) image;
  final GameProject? Function(String) project;
  final ValueChanged<GameArtBrief> create, close;
  final void Function(String, void Function(GameArtBrief)) change;
  final ValueChanged<Map<String, String>> deliver;
  final Future<void> Function(GameArtBrief, bool current) pick;
  final bool? current;
  final bool Function(GameArtBrief, int revision)? install;
  final ValueChanged<String>? leave;
  final Widget Function(GameArtBrief?, VoidCallback, Widget)? drop;
}

String _role(BuildContext ctx, ArtRole role) {
  final l = ctx.l10n;
  return switch (role) {
    ArtRole.cover => l.gwArtCover,
    ArtRole.banner => l.gwArtBanner,
    ArtRole.logo => l.gwArtLogo,
    ArtRole.backdrop => l.gwArtBackground,
    ArtRole.portrait => l.gwArtPortrait,
    ArtRole.expression => l.gwArtExpression,
    ArtRole.style => l.gwArtStyle,
    ArtRole.resource => l.gwArtOther,
  };
}

Future<void> openArtDesk(
  BuildContext context,
  ArtDesk desk,
  String project, {
  String? focus,
}) => showStudioDialog<void>(
  context: context,
  builder: (ctx) => StudioDialogFrame(
    title: ctx.l10n.gwArt,
    glyph: UiGlyphs.palette,
    width: 1000,
    maxHeight: 850,
    bodyPadding: EdgeInsets.zero,
    body: ArtWorkspace(desk: desk, project: project, focus: focus, modal: true),
  ),
);

String _publicBrief(BuildContext ctx, GameArtBrief job, int index) =>
    '${_role(ctx, job.role)}  ·  ${(index + 1).toString().padLeft(2, '0')}';

void _stepArtStrip(BuildContext context, ScrollController strip, double delta) {
  final target = (strip.offset + delta).clamp(
    0.0,
    strip.position.maxScrollExtent,
  );
  if (MediaQuery.disableAnimationsOf(context)) {
    strip.jumpTo(target);
  } else {
    strip.animateTo(
      target,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }
}

typedef _PickedArt = ({String id});

class ArtWorkspace extends StatefulWidget {
  const ArtWorkspace({
    super.key,
    required this.desk,
    required this.project,
    this.focus,
    this.modal = false,
    this.openAudio,
    this.source,
    this.onSelect,
  });
  final ArtDesk desk;
  final String project;
  final bool modal;
  final GameProject? source;
  final ValueChanged<String?>? onSelect;
  final String? focus;
  final ValueChanged<GameScene>? openAudio;
  @override
  State<ArtWorkspace> createState() => _ArtWorkspaceState();
}

class _ArtWorkspaceState extends State<ArtWorkspace> {
  ArtDesk get desk => widget.desk;
  late String? focus = widget.focus;
  bool compare = false, confirm = false;
  String? revealed;
  String? issue;
  final strip = ScrollController();
  @override
  void dispose() {
    strip.dispose();
    super.dispose();
  }

  void select(String? id) => setState(() {
    focus = id;
    widget.onSelect?.call(id);
    issue = null;
    confirm = compare = false;
    revealed = null;
  });

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: desk.events,
    builder: (_, _) {
      final p = widget.source ?? desk.project(widget.project);
      if (p == null) {
        return Center(child: Text(context.l10n.gwUnreadableProjects));
      }
      final jobs = desk.read().where((b) => b.project == p.id).toList();
      final job =
          jobs.where((b) => b.id == focus).firstOrNull ?? jobs.firstOrNull;
      final l = context.l10n, c = context.ui;
      final count = jobs.where((b) => b.delivered != null).length;
      final author = desk.install != null;
      final concealed = p.spoilerFree && job?.id != revealed;
      void add() async {
        final result = await _request(context, p);
        if (result == null || !mounted) return;
        desk.create(result);
        select(result.id);
        if (strip.hasClients) strip.jumpTo(0);
      }

      void exit() {
        if (widget.modal) Navigator.of(context).pop();
        desk.leave?.call(p.id);
      }

      final pad = widget.modal ? 22.0 : 36.0;
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1190),
          child: LayoutBuilder(
            builder: (ctx, size) {
              final narrow = size.maxWidth < 680;
              final inset = narrow ? 15.0 : pad;
              final actions = <Widget>[
                if (p.spoilerFree && job != null)
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    key: const Key('art-reveal'),
                    tooltip: concealed ? l.gwArtUnveil : l.gwArtNeutral,
                    onTap: () => setState(() {
                      focus = job.id;
                      widget.onSelect?.call(job.id);
                      revealed = concealed ? job.id : null;
                      compare = false;
                    }),
                    children: [
                      UiGlyph(concealed ? UiGlyphs.eye : UiGlyphs.eyeOff),
                      if (!narrow)
                        Text(concealed ? l.gwArtUnveil : l.gwArtNeutral),
                    ],
                  ),
                if (author && job != null)
                  UiBtn(
                    key: const Key('art-create'),
                    tone: UiBtnTone.normal,
                    tooltip: l.gwCommission,
                    onTap: add,
                    children: [
                      const UiGlyph(UiGlyphs.plus),
                      if (!narrow) Text(l.gwCommission),
                    ],
                  ),
                if (job != null && desk.leave != null)
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    tooltip: author ? l.gwArtNext : l.gwArtWorkshop,
                    onTap: exit,
                    children: [
                      UiGlyph(author ? UiGlyphs.palette : UiGlyphs.layers),
                      if (size.maxWidth > 825)
                        Text(author ? l.gwArtNext : l.gwArtWorkshop),
                    ],
                  ),
                if (job != null && !concealed && job.ready)
                  UiBtn(
                    key: const Key('art-send'),
                    tone: UiBtnTone.solid,
                    onTap: () => desk.deliver({job.id: job.selected!}),
                    children: [
                      const UiGlyph(UiGlyphs.send),
                      Text(
                        job.deliveries.contains(job.selected)
                            ? l.gwArtRestore
                            : l.gwArtSubmit,
                      ),
                    ],
                  ),
                if (author &&
                    job != null &&
                    !concealed &&
                    job.delivered != null &&
                    !job.ready)
                  UiBtn(
                    key: const Key('art-install'),
                    tone: UiBtnTone.solid,
                    onTap: job.installed(p) == job.delivered
                        ? null
                        : () {
                            final ok = desk.install!(job, p.revision);
                            setState(
                              () => issue = ok
                                  ? null
                                  : job.role.staged && job.scene(p) == null
                                  ? l.gwArtNoTarget
                                  : l.bridge_conflict,
                            );
                          },
                    children: [
                      const UiGlyph(UiGlyphs.check),
                      Text(
                        job.installed(p) == job.delivered
                            ? l.gwArtApplied
                            : l.gwArtApply,
                      ),
                    ],
                  ),
              ];
              final heading = job == null
                  ? l.gwArt
                  : concealed
                  ? _publicBrief(context, job, jobs.indexOf(job))
                  : job.name;
              final header = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(
                    heading,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: literaryType(narrow ? 22 : 26, c.ink),
                  ),
                  if (jobs.length > 1 || !heading.contains(p.title))
                    Text(
                      jobs.length > 1
                          ? '${p.title}    ·    $count / ${jobs.length}  ${l.gwArtSent}'
                          : p.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(12.5, color: c.muted),
                    ),
                ],
              );
              final controls = Wrap(
                alignment: WrapAlignment.end,
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actions,
              );
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  inset,
                  narrow ? 16 : 26,
                  inset,
                  30,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (narrow) ...[
                      header,
                      if (actions.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        controls,
                      ],
                    ] else
                      Row(
                        spacing: 15,
                        children: [
                          Expanded(child: header),
                          controls,
                        ],
                      ),
                    if (issue != null)
                      Text(issue!, style: UiText.sans(12, color: c.error)),
                    const SizedBox(height: 20),
                    if (job == null) ...[
                      if (author) _empty(add),
                    ] else ...[
                      if (jobs.length > 1) ...[
                        _briefs(jobs, p, job),
                        const SizedBox(height: 21),
                      ],
                      if (concealed)
                        _shield(job)
                      else
                        ..._detail(p, job, jobs, narrow),
                      if (author)
                        Align(
                          alignment: Alignment.centerRight,
                          child: UiBtn(
                            tone: UiBtnTone.ghost,
                            size: UiBtnSize.small,
                            onTap: () => setState(() => confirm = !confirm),
                            children: [Text(l.gwArtClose)],
                          ),
                        ),
                      if (confirm)
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              l.gwArtCancelHint,
                              style: UiText.sans(12, color: c.muted),
                            ),
                            UiBtn(
                              tone: UiBtnTone.ghost,
                              onTap: () => setState(() => confirm = false),
                              children: [Text(l.common_cancel)],
                            ),
                            UiBtn(
                              tone: UiBtnTone.danger,
                              onTap: () {
                                desk.close(job);
                                select(null);
                              },
                              children: [Text(l.gwArtClose)],
                            ),
                          ],
                        ),
                    ],
                    if (!widget.modal && !p.spoilerFree) ..._assets(p),
                  ],
                ),
              );
            },
          ),
        ),
      );
    },
  );
  Widget _empty(VoidCallback add) {
    final c = context.ui, l = context.l10n;
    return UiPressable(
      key: const Key('art-empty'),
      onTap: add,
      builder: (_, hover) => Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: hover ? c.strong : c.line),
          color: hover ? c.control : c.card,
        ),
        child: Row(
          spacing: 20,
          children: [
            CustomPaint(
              painter: _Dashes(c.faint),
              child: SizedBox(
                width: 51,
                height: 66,
                child: Center(child: UiGlyph(UiGlyphs.plus, color: c.muted)),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 5,
                children: [
                  Text(l.gwCommission, style: literaryType(19, c.ink)),
                  Text(
                    l.gwArtTray,
                    style: UiText.sans(12.5, color: c.muted, height: 1.6),
                  ),
                ],
              ),
            ),
            UiGlyph(UiGlyphs.arrowRight, color: c.muted),
          ],
        ),
      ),
    );
  }

  Widget _briefs(List<GameArtBrief> jobs, GameProject p, GameArtBrief job) {
    final c = context.ui;
    return LayoutBuilder(
      builder: (ctx, box) {
        final arrows = jobs.length * 124 > box.maxWidth;
        final span = arrows ? box.maxWidth - 68 : box.maxWidth;
        final perPage = math.max(1, (span / 118).floor());
        final width = math.min(148.0, (span + 8) / perPage);
        void step(int direction) =>
            _stepArtStrip(ctx, strip, direction * width * perPage);
        final l = ctx.l10n;
        return SizedBox(
          height: 118,
          child: Row(
            spacing: 4,
            children: [
              if (arrows)
                UiIconBox(
                  glyph: UiGlyphs.chevronLeft,
                  tooltip: l.gwPrevPage,
                  onTap: () => step(-1),
                ),
              Expanded(
                child: ListView.builder(
                  controller: strip,
                  scrollDirection: Axis.horizontal,
                  itemCount: jobs.length,
                  itemExtent: width,
                  itemBuilder: (ctx, i) {
                    final b = jobs[i], active = b.id == job.id;
                    final hide = p.spoilerFree && b.id != revealed;
                    final id = hide ? null : b.selected;
                    final label = hide ? _publicBrief(ctx, b, i) : b.name;
                    final tile = UiPressable(
                      key: ValueKey('art-tab-${b.id}'),
                      onTap: () => select(b.id),
                      builder: (_, hover) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Column(
                          spacing: 6,
                          children: [
                            Expanded(
                              child: Container(
                                clipBehavior: Clip.antiAlias,
                                padding: const EdgeInsets.all(5),
                                decoration: BoxDecoration(
                                  color: active
                                      ? c.accent.withValues(alpha: .085)
                                      : hover
                                      ? c.control
                                      : c.card,
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(
                                    color: active
                                        ? c.accent
                                        : hover
                                        ? c.strong
                                        : c.line,
                                  ),
                                ),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (id != null)
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(5),
                                        child: Image(
                                          image: desk.image(id),
                                          fit: b.role.transparent
                                              ? BoxFit.contain
                                              : BoxFit.cover,
                                          errorBuilder: (_, _, _) => UiGlyph(
                                            UiGlyphs.image,
                                            color: c.faint,
                                          ),
                                        ),
                                      )
                                    else
                                      Center(
                                        child: _ArtOutline(
                                          b,
                                          width - 35,
                                          72,
                                          ratio: true,
                                        ),
                                      ),
                                    if (b.delivered != null || b.ready)
                                      Align(
                                        alignment: Alignment.topRight,
                                        child: Container(
                                          decoration: const BoxDecoration(
                                            color: Colors.black87,
                                            shape: BoxShape.circle,
                                          ),
                                          padding: const EdgeInsets.all(4),
                                          child: UiGlyph(
                                            b.ready
                                                ? UiGlyphs.clock
                                                : UiGlyphs.check,
                                            color: b.ready
                                                ? c.goldInk
                                                : Colors.white,
                                            size: 11,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                12,
                                color: active || hover ? c.ink : c.muted,
                                weight: active
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                    return _drop(b, tile);
                  },
                ),
              ),
              if (arrows)
                UiIconBox(
                  glyph: UiGlyphs.chevronRight,
                  tooltip: l.gwNextPage,
                  onTap: () => step(1),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _drop(GameArtBrief b, Widget child) {
    final tile = desk.drop?.call(b, () {}, child) ?? child;
    return DragTarget<_PickedArt>(
      onAcceptWithDetails: (d) {
        desk.change(b.id, (job) => job.offer(d.data.id));
        if (focus != b.id) select(b.id);
      },
      builder: (ctx, over, _) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: over.isEmpty
              ? null
              : Border.all(width: 2, color: ctx.ui.accent),
        ),
        child: tile,
      ),
    );
  }

  Widget _shield(GameArtBrief b) {
    final c = context.ui, l = context.l10n;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 15),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.line),
      ),
      child: Column(
        spacing: 14,
        children: [
          _ArtOutline(b, 160, 120, ratio: true),
          Text(
            '${b.width} × ${b.height}',
            style: UiText.mono(12, color: c.muted),
          ),
          Text(l.gwMaySpoil, style: UiText.sans(13, color: c.muted)),
        ],
      ),
    );
  }

  List<Widget> _assets(GameProject p) {
    final c = context.ui, l = context.l10n;
    final images = p.artworkIds.toSet().toList();
    final pages = p.scenes;
    Widget heading(String label, int count) => Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 12),
      child: Row(
        spacing: 10,
        children: [
          Text(
            label,
            style: UiText.sans(14, weight: FontWeight.w600, color: c.ink),
          ),
          Text('$count', style: UiText.mono(12, color: c.muted)),
        ],
      ),
    );
    return [
      if (images.isNotEmpty) ...[
        heading(l.gwMediaAssets, images.length),
        LayoutBuilder(
          builder: (ctx, box) {
            final n = math.max(2, (box.maxWidth / 150).floor());
            final width = (box.maxWidth - 10 * (n - 1)) / n;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final id in images)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: UiPressable(
                      onTap: () => openArtImage(
                        context,
                        l.gwMediaAssets,
                        desk.image(id),
                      ),
                      builder: (_, hover) => Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            color: c.card,
                            width: width,
                            height: width * .71,
                            child: Image(
                              image: desk.image(id),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  UiGlyph(UiGlyphs.image, color: c.error),
                            ),
                          ),
                          if (hover)
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                shape: BoxShape.circle,
                              ),
                              child: Padding(
                                padding: EdgeInsets.all(8),
                                child: UiGlyph(
                                  UiGlyphs.expand,
                                  color: Colors.white,
                                  size: 15,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
      if (widget.openAudio != null && pages.isNotEmpty) ...[
        heading(l.gwSoundLab, pages.where((s) => s.hasAudio).length),
        for (final s in pages)
          UiPressable(
            onTap: () => widget.openAudio!(s),
            builder: (_, hover) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
              decoration: BoxDecoration(
                color: hover ? c.card : null,
                border: Border(bottom: BorderSide(color: c.line)),
              ),
              child: Row(
                spacing: 12,
                children: [
                  if (s.art != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: Image(
                        image: desk.image(s.art!),
                        width: 50,
                        height: 34,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            UiGlyph(UiGlyphs.image, color: c.faint),
                      ),
                    )
                  else
                    SizedBox(
                      width: 50,
                      height: 34,
                      child: Center(
                        child: UiGlyph(soundWaveGlyph, color: c.faint),
                      ),
                    ),
                  Expanded(
                    child: Text(
                      s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(13, color: c.ink),
                    ),
                  ),
                  if (s.hasAudio)
                    Flexible(
                      child: Text(
                        [
                          for (final t in s.sounds.keys)
                            gameTrackTitle(context, t),
                          if (s.narrate) l.gwAudioSpeech,
                        ].join('  ·  '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(12, color: c.muted),
                      ),
                    ),
                  UiGlyph(
                    s.hasAudio ? UiGlyphs.chevronRight : UiGlyphs.plus,
                    color: s.hasAudio ? c.ink : c.faint,
                    size: 15,
                  ),
                ],
              ),
            ),
          ),
      ],
    ];
  }

  List<Widget> _detail(
    GameProject p,
    GameArtBrief b,
    List<GameArtBrief> jobs,
    bool narrow,
  ) {
    final c = context.ui, l = context.l10n;
    final scene = b.scene(p);
    final installed = b.installed(p);
    final selected = b.selected;
    final alternatives = {
      if (installed != null && !p.id.startsWith('shelf:')) installed,
      if (b.delivered != null) b.delivered!,
      ...b.references,
      ...b.candidates,
    }..remove(selected);
    final references = {
      ...b.references,
      if (!p.spoilerFree) ...[
        if (!p.id.startsWith('shelf:')) ...p.artworkIds,
        for (final r in p.documents)
          if (r.art != null) r.art!,
        for (final other in jobs)
          if (other.delivered != null && other.id != b.id) other.delivered!,
      ],
    };
    void change(void Function(GameArtBrief) apply) => desk.change(b.id, apply);
    Widget section(String label, int count) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Text(
            label,
            style: UiText.sans(12.5, color: c.ink, weight: FontWeight.w600),
          ),
          const SizedBox(width: 8),
          Text('$count', style: UiText.mono(11, color: c.faint)),
        ],
      ),
    );
    Widget preview(String? image, String label) {
      final layer = b.role;
      final framed = Stack(
        fit: StackFit.expand,
        children: [
          if (layer.staged)
            StagePicture(
              image: desk.image,
              cover: true,
              backdrop: layer == ArtRole.backdrop ? image : scene?.art,
              portrait: layer == ArtRole.portrait ? image : scene?.portrait,
              expression: layer == ArtRole.expression
                  ? image
                  : layer == ArtRole.portrait
                  ? null
                  : scene?.expression,
            )
          else if (image != null && layer.jacket)
            Center(
              child: AspectRatio(
                aspectRatio: layer == ArtRole.cover ? 2 / 3 : 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image(
                        image: desk.image(image),
                        fit: layer == ArtRole.logo
                            ? BoxFit.contain
                            : BoxFit.cover,
                      ),
                      if (layer == ArtRole.cover)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.fromLTRB(6, 28, 6, 12),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.transparent, Colors.black87],
                              ),
                            ),
                            child: Text(
                              p.title,
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                16,
                                color: Colors.white,
                                weight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            )
          else if (image != null)
            Image(image: desk.image(image), fit: BoxFit.contain),
          if (image == null)
            Align(
              alignment: layer.transparent && scene?.art != null
                  ? const Alignment(.64, 0)
                  : Alignment.center,
              child: UiPressable(
                onTap: () => desk.pick(b, false),
                builder: (_, hover) => Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: .23),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: _ArtOutline(b, 170, narrow ? 118 : 192, ratio: true),
                ),
              ),
            ),
          if (image != null)
            Positioned(
              top: 9,
              right: 9,
              child: UiIconBox(
                glyph: UiGlyphs.expand,
                tone: UiIconBoxTone.media,
                tooltip: l.gwArtEnlarge,
                onTap: () => openArtImage(context, b.name, desk.image(image)),
              ),
            ),
          if (image != null || scene?.art != null)
            Positioned(
              top: 6,
              left: 6,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 4,
                  ),
                  child: Text(
                    label,
                    style: UiText.sans(11, color: Colors.white),
                  ),
                ),
              ),
            ),
        ],
      );
      return Expanded(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: ColoredBox(color: c.bg, child: framed),
        ),
      );
    }

    final canvas = SizedBox(
      height: narrow ? 199 : 328,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (compare && alternatives.isNotEmpty)
            preview(
              alternatives.first,
              alternatives.first == installed
                  ? l.gwArtOld
                  : b.references.contains(alternatives.first)
                  ? l.gwArtRefImages
                  : l.gwArtDrafts,
            ),
          preview(selected, compare ? l.gwArtPreview : l.gwArtStage),
        ],
      ),
    );
    final previewBox = _drop(b, canvas);
    final specs = Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l.gwArtArrange,
                  style: UiText.sans(14, weight: FontWeight.w600, color: c.ink),
                ),
              ),
              if (desk.install != null)
                UiIconBox(
                  glyph: UiGlyphs.pencil,
                  tooltip: l.gwArtEdit,
                  onTap: () async {
                    final next = await _request(context, p, b);
                    if (!mounted || next == null) return;
                    change(
                      (job) => job
                        ..name = next.name
                        ..note = next.note
                        ..width = next.width
                        ..height = next.height,
                    );
                  },
                ),
            ],
          ),
          Text(
            [
              _role(context, b.role),
              if (scene != null) scene.name,
            ].join('  ·  '),
            style: UiText.sans(12, color: c.muted),
          ),
          Text(
            '${b.width} × ${b.height}    ${b.ratio}',
            style: UiText.mono(12, color: c.goldInk),
          ),
          if (b.role.transparent)
            Text(l.gwArtTrans, style: UiText.sans(12, color: c.muted)),
          if (b.note.isNotEmpty)
            SelectableText(
              b.note,
              style: UiText.sans(13, color: c.ink, height: 1.65),
            ),
          if (scene != null && scene.body.isNotEmpty)
            Text(
              scene.body,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(12, color: c.muted),
            ),
          if (b.delivered != null)
            Text(
              '${l.gwArtSent}  ·  v${b.deliveries.length}',
              style: UiText.sans(12, color: c.ok),
            ),
          UiBtn(
            tone: UiBtnTone.ghost,
            onTap: () => Clipboard.setData(
              ClipboardData(
                text: [
                  b.name,
                  _role(context, b.role),
                  '${b.width} × ${b.height}  ${b.ratio}',
                  if (b.role.transparent) l.gwArtTrans,
                  if (b.note.isNotEmpty) b.note,
                ].join('\n'),
              ),
            ),
            children: [const UiGlyph(UiGlyphs.copy), Text(l.gwArtPrompt)],
          ),
        ],
      ),
    );
    Widget thumbs(Iterable<String> images, {bool refs = false}) =>
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 8,
            children: [
              for (final id in images)
                Draggable<_PickedArt>(
                  data: (id: id),
                  dragAnchorStrategy: pointerDragAnchorStrategy,
                  feedback: Padding(
                    padding: const EdgeInsets.all(7),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image(
                        image: desk.image(id),
                        width: 92,
                        height: 72,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  child: Semantics(
                    button: true,
                    selected: refs ? b.references.contains(id) : selected == id,
                    label: refs ? l.gwArtRefImages : l.gwArtDrafts,
                    child: InkWell(
                      key: ValueKey('art-${refs ? 'ref' : 'pick'}-$id'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => change((j) {
                        if (refs) {
                          j.toggleReference(id);
                        } else {
                          j.offer(id);
                        }
                      }),
                      child: Container(
                        width: narrow ? 86 : 141,
                        height: narrow ? 73 : 106,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color:
                                (refs
                                    ? b.references.contains(id)
                                    : selected == id)
                                ? c.accent
                                : c.line,
                            width: 1.5,
                          ),
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: Image(
                                image: desk.image(id),
                                fit: BoxFit.contain,
                              ),
                            ),
                            if (refs
                                ? b.references.contains(id)
                                : id == b.delivered)
                              Positioned(
                                right: 2,
                                bottom: 2,
                                child: Container(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: c.ok,
                                  ),
                                  padding: const EdgeInsets.all(2),
                                  child: UiGlyph(
                                    UiGlyphs.check,
                                    size: 11,
                                    color: c.bg,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
    return [
      if (narrow) ...[
        previewBox,
        const SizedBox(height: 12),
        specs,
      ] else
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 7, child: previewBox),
            const SizedBox(width: 20),
            Expanded(flex: 3, child: specs),
          ],
        ),
      const SizedBox(height: 14),
      Wrap(
        spacing: 7,
        runSpacing: 8,
        children: [
          UiBtn(
            key: const Key('art-pick-file'),
            onTap: () => desk.pick(b, false),
            children: [const UiGlyph(UiGlyphs.upload), Text(l.gwArtPick)],
          ),
          if (desk.current == true)
            UiBtn(
              onTap: () => desk.pick(b, true),
              children: [const UiGlyph(UiGlyphs.image), Text(l.gwArtCurrent)],
            ),
          if (alternatives.isNotEmpty && selected != null)
            UiBtn(
              key: const Key('art-compare'),
              tone: compare ? UiBtnTone.accent : UiBtnTone.ghost,
              onTap: () => setState(() => compare = !compare),
              children: [const UiGlyph(UiGlyphs.layers), Text(l.gwArtCompare)],
            ),
          if (selected != null)
            UiBtn(
              tone: UiBtnTone.ghost,
              onTap: () => change((j) => j.toggleReference(selected)),
              children: [
                Text(
                  b.references.contains(selected) ? l.gwArtUnref : l.gwArtRef,
                ),
              ],
            ),
          if (selected != null && !b.deliveries.contains(selected))
            UiIconButton(
              glyph: UiGlyphs.trash,
              tooltip: l.common_delete,
              onPressed: () => change((j) => j.retract(selected)),
            ),
        ],
      ),
      const SizedBox(height: 14),
      if (b.candidates.isNotEmpty) ...[
        section(l.gwArtDrafts, b.candidates.length),
        thumbs(b.candidates),
        const SizedBox(height: 10),
      ],
      if (references.isNotEmpty) ...[
        section(l.gwArtRefImages, references.length),
        thumbs(references, refs: true),
        const SizedBox(height: 6),
        Text(l.gwArtUsage, style: UiText.sans(11.5, color: c.muted)),
      ],
    ];
  }
}

class _ArtOutline extends StatelessWidget {
  const _ArtOutline(this.brief, this.width, this.height, {this.ratio = false});
  final bool ratio;
  final GameArtBrief brief;
  final double width, height;
  @override
  Widget build(BuildContext context) {
    final r = brief.width / brief.height;
    return CustomPaint(
      painter: _Dashes(context.ui.faint),
      child: SizedBox(
        width: math.min(width, height * r),
        height: math.min(height, width / r),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                UiGlyph(UiGlyphs.plus, color: context.ui.muted),
                if (ratio)
                  Text(
                    brief.ratio,
                    style: UiText.mono(11, color: context.ui.muted),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Dashes extends CustomPainter {
  const _Dashes(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(7)),
      );
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..color = color
      ..strokeWidth = 1;
    for (final m in outline.computeMetrics()) {
      for (double i = 0; i < m.length; i += 7) {
        canvas.drawPath(m.extractPath(i, i + 4), stroke);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashes old) => old.color != color;
}

Future<void> openArtImage(
  BuildContext context,
  String title,
  ImageProvider image,
) => showStudioDialog<void>(
  context: context,
  builder: (ctx) => StudioDialogFrame(
    title: title,
    glyph: UiGlyphs.image,
    width: 1240,
    maxHeight: 885,
    body: InteractiveViewer(
      maxScale: 5,
      child: Center(
        child: Image(
          image: image,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) =>
              Text(ctx.l10n.onlineGallery_imageUnavailable),
        ),
      ),
    ),
  ),
);
