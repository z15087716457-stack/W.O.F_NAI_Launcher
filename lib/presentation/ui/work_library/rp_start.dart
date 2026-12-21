import 'dart:async';
import '../../../data/models/text_studio/text_narrative_stage_parser.dart';
import '../text_studio/text_studio_visual_stage.dart';
import '../text_studio/text_studio_canvas_fx.dart';
import 'package:flutter/material.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/models/rp_project.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_inputs.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import '../kit/ui_colors.dart';

Future<int?> pickRpOpening(
  BuildContext context,
  RpProject doc,
  List<int> available,
  ImageProvider Function(String) image,
) {
  return showStudioDialog<int>(
    context: context,
    builder: (ctx) => rpOpeningFrame(ctx, doc, available, image),
  );
}

Widget rpOpeningFrame(
  BuildContext ctx,
  RpProject doc,
  List<int> available,
  ImageProvider Function(String) image,
) {
  final l = ctx.l10n, c = ctx.ui;
  return StudioDialogFrame(
    title: l.rpwChoose,
    subtitle: doc.title,
    width: 560,
    body: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          for (final (i, o) in doc.openings.indexed)
            if (available.contains(i) || o.options['locked'] != 'hidden')
              Builder(
                builder: (_) {
                  final unlocked = available.contains(i);
                  final show = unlocked || o.options['locked'] == 'show';
                  final imageId = show
                      ? o.options['cover'] as String? ?? doc.cover
                      : '';
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      UiBtn(
                        key: Key('rp-begin-$i'),
                        onTap: unlocked ? () => Navigator.pop(ctx, i) : null,
                        children: [
                          if (imageId.isNotEmpty)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: Image(
                                image: image(imageId),
                                width: 44,
                                height: 30,
                                fit: BoxFit.cover,
                              ),
                            ),
                          Expanded(
                            child: Text(
                              show
                                  ? o.options['title'] as String? ??
                                        '${l.gwEntry} ${i + 1}'
                                  : o.options['locked'] == 'hint'
                                  ? o.options['hint'] as String? ?? l.rpwLocked
                                  : '？',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (!unlocked) Text(l.rpwLocked),
                        ],
                      ),
                      if (show)
                        for (final s in [
                          o.options['description'],
                          o.options['tags'],
                        ])
                          if (s is String && s.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                s,
                                style: UiText.sans(12, color: c.muted),
                              ),
                            ),
                    ],
                  );
                },
              ),
        ],
      ),
    ),
  );
}

Future<String?> pickRpIdentity(
  BuildContext context,
  RpProject doc,
  RpMap options,
  List<TextPersona> personas,
) {
  final l = context.l10n;
  final mode = options['identity'];
  String name = doc.player.split('\n').first;
  String background = doc.player.split('\n').skip(1).join('\n');
  return showStudioDialog<String>(
    context: context,
    builder: (ctx) => StudioDialogFrame(
      title: l.rpBindTitle,
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            if (mode == 'roles')
              for (final role in rpRows(options['roles']))
                UiBtn(
                  onTap: () => Navigator.pop(
                    ctx,
                    "${role['name']}\n${role['profile'] ?? ''}",
                  ),
                  children: [Text(role['name'] as String)],
                ),
            if (mode != 'roles') ...[
              UiTextInput(
                value: name,
                hint: l.rpStageLabel,
                onChanged: (v) => name = v,
              ),
              if (mode == 'free') ...[
                UiTextInput(
                  value: background,
                  hint: l.gwShelfDescription,
                  onChanged: (v) => background = v,
                ),
                for (final p in personas)
                  UiBtn(
                    onTap: () =>
                        Navigator.pop(ctx, '${p.name}\n${p.toContextBlock()}'),
                    children: [Text(p.name)],
                  ),
              ],
              UiBtn(
                tone: UiBtnTone.solid,
                onTap: () {
                  if (name.trim().isNotEmpty) {
                    Navigator.pop(ctx, '${name.trim()}\n$background'.trim());
                  }
                },
                children: [Text(l.stageRpStart)],
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

Future<String?> pickRpSource(BuildContext context, List<TextStory> stories) {
  final l = context.l10n;
  return showStudioDialog<String>(
    context: context,
    builder: (ctx) => StudioDialogFrame(
      title: l.rpwCarry,
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            UiBtn(
              onTap: () => Navigator.pop(ctx, ''),
              children: [Text(l.stageRpStartNew)],
            ),
            for (final s in stories)
              UiBtn(
                onTap: () => Navigator.pop(ctx, s.id),
                children: [
                  Expanded(
                    child: Text(
                      '${s.rp.ending['name'] ?? s.title} · v${s.timeline.origin!.edition} · ${s.updatedAt.toLocal().toString().substring(0, 16)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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

Future<void> showRpCollection(
  BuildContext context,
  RpProject doc,
  Set<String> earned,
  ImageProvider Function(String) image,
  TextReadingPrefs prefs,
  Future<void> Function(RpProject, String, RpBeat?) sound,
  VoidCallback stop,
) async {
  await showStudioDialog<void>(
    context: context,
    builder: (ctx) =>
        rpCollectionFrame(ctx, doc, earned, image, prefs, sound, stop),
  );
}

Widget rpCollectionFrame(
  BuildContext context,
  RpProject doc,
  Set<String> earned,
  ImageProvider Function(String) image,
  TextReadingPrefs prefs,
  Future<void> Function(RpProject, String, RpBeat?) sound,
  VoidCallback stop,
) {
  final l = context.l10n, c = context.ui;
  final kinds = {
    'ending': l.rpwEnding,
    'achievement': l.rpwAchievement,
    'art': l.rpwGallery,
    'person': l.rpwCodex,
    'scene': l.rpwPlayback,
    'music': l.rpwMusic,
    'secret': l.rpwSecret,
    'item': l.rpwItem,
    'title': l.rpwBadge,
  };
  final list = <RpMap>[
    for (final group in ['endings', 'awards'])
      for (final row in rpRows(doc.rules[group]))
        {
          ...row,
          'category': group == 'endings'
              ? 'ending'
              : row['kind'] ?? 'achievement',
          'earned': earned.contains(
            "${group == 'endings' ? 'ending' : 'award'}:${row['id']}",
          ),
        },
  ].where((e) => e['earned'] == true || e['locked'] != 'hidden').toList();
  var filter = '';
  String? playing;
  return StatefulBuilder(
    builder: (ctx, refresh) {
      Widget media(String path) => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image(
          image: image(path),
          height: 204,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => Text(l.rpwMissing),
        ),
      );
      Widget entry(RpMap a) {
        final category = a['category'];
        if (a['earned'] != true) {
          return Text(
            '${l.rpwLocked} · ${a['locked'] == 'show'
                ? a['name']
                : a['locked'] == 'hint'
                ? a['hint'] ?? '？'
                : '？'}',
            style: UiText.sans(13, color: c.muted),
          );
        }
        final actor = category == 'person'
            ? doc.actors.where((v) => v.id == a['person']).firstOrNull
            : null;
        final cover = a['cover'] as String? ?? '';
        final gallery = <String>{
          if (cover.isNotEmpty) cover,
          if (actor != null) ...actor.referencedFileNames,
        };
        final track = category == 'music'
            ? doc.audio.where((v) => v.customRef == a['track']).firstOrNull
            : null;
        final start = category == 'scene'
            ? doc.openings.indexWhere((v) => v.id == a['scene'])
            : -1;
        final lines = rpRows(a['lines']);
        final scripted = lines
            .map(
              (v) => RpBeat.read({
                'id': rpId(),
                'text': '',
                'cues': <String, String>{},
                ...v,
              }),
            )
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text(
              '${kinds[category] ?? category}  ·  ${a['name']}',
              style: UiText.sans(14, color: c.ink, weight: FontWeight.w600),
            ),
            if (actor != null)
              Text(actor.name, style: UiText.sans(13, color: c.ink)),
            if (gallery.isNotEmpty)
              SizedBox(
                height: 208,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final path in gallery)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GestureDetector(
                          onTap: () => showStudioDialog<void>(
                            context: ctx,
                            builder: (_) => StudioDialogFrame(
                              title: a['name'] as String,
                              width: 880,
                              body: SizedBox(
                                height: 490,
                                child: InteractiveViewer(
                                  child: Image(
                                    image: image(path),
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          child: media(path),
                        ),
                      ),
                  ],
                ),
              ),
            if (a['description'] is String)
              Text(
                a['description'] as String,
                style: UiText.sans(13, color: c.muted),
              ),
            if (track != null)
              UiBtn(
                key: ValueKey('music-${a['id']}'),
                onTap: () {
                  final idle = playing != a['id'];
                  stop();
                  refresh(() => playing = idle ? a['id'] as String : null);
                  if (idle) {
                    unawaited(
                      sound(doc, '<bgm id="${track.customRef}"/>', null),
                    );
                  }
                },
                children: [
                  Flexible(
                    child: Text(
                      playing == a['id'] ? l.slideshow_pause : track.name,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            if (start >= 0 || scripted.isNotEmpty)
              UiBtn(
                key: ValueKey('replay-${a['id']}'),
                onTap: () async {
                  stop();
                  refresh(() => playing = null);
                  final source = start >= 0 ? doc.resolveOpening(start) : doc;
                  final beats = start >= 0
                      ? source.openings[start].lines
                      : scripted;
                  await showStudioDialog<void>(
                    context: ctx,
                    builder: (frame) => StudioDialogFrame(
                      width: 920,
                      title: a['name'] as String,
                      subtitle: l.rpwLocal,
                      body: _GalleryScene(
                        source,
                        beats,
                        image,
                        prefs,
                        sound,
                        stop,
                      ),
                    ),
                  );
                },
                children: [Text(l.rpwPlayback)],
              ),
            Divider(color: c.line),
          ],
        );
      }

      final options = {
        '': l.wlAll,
        for (final k in kinds.entries)
          if (list.any((a) => a['category'] == k.key && a['earned'] == true))
            k.key: k.value,
      };
      return StudioDialogFrame(
        width: 635,
        title: l.rpwCollections,
        subtitle:
            '${doc.title} · ${list.where((a) => a['earned'] == true).length} / ${list.length}',
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              if (list.isEmpty) Text(l.rpwNothing),
              if (options.length > 1)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final k in options.entries)
                      UiBtn(
                        key: ValueKey('filter-${k.key}'),
                        tone: k.key == filter
                            ? UiBtnTone.solid
                            : UiBtnTone.ghost,
                        onTap: () {
                          stop();
                          refresh(() {
                            playing = null;
                            filter = k.key;
                          });
                        },
                        children: [Text(k.value)],
                      ),
                  ],
                ),
              for (final a in list)
                if (filter.isEmpty ||
                    filter == a['category'] && a['earned'] == true)
                  entry(a),
            ],
          ),
        ),
      );
    },
  );
}

class _GalleryScene extends StatefulWidget {
  const _GalleryScene(
    this.doc,
    this.beats,
    this.image,
    this.prefs,
    this.sound,
    this.stop,
  );
  final RpProject doc;
  final List<RpBeat> beats;
  final ImageProvider Function(String) image;
  final TextReadingPrefs prefs;
  final Future<void> Function(RpProject, String, RpBeat?) sound;
  final VoidCallback stop;
  @override
  State<_GalleryScene> createState() => _GallerySceneState();
}

class _GallerySceneState extends State<_GalleryScene> {
  Timer? _timer;
  int cueMillis = 0;
  final cueTimers = <Timer>[];
  void cancelCues() {
    for (final timer in cueTimers) {
      timer.cancel();
    }
    cueTimers.clear();
    cueMillis = 0;
  }

  int index = 0;
  bool playing = false;
  String raw(int i) => widget.beats
      .take(i + 1)
      .map((b) => b.markup(widget.doc.actors))
      .join('\n\n');
  void seek(int i, {bool play = false}) {
    _timer?.cancel();
    cancelCues();
    if (!play) widget.stop();
    setState(() {
      playing = play;
      index = i;
    });
    if (!play) return;
    final beat = widget.beats[i];
    unawaited(widget.sound(widget.doc, raw(i), beat));
    final sequence = RpSequence(widget.doc, beat);
    for (final ms
        in sequence.events
            .where((e) => e.ms > 0 && e.op is TextStageVisualOp)
            .map((e) => e.ms)
            .toSet()) {
      cueTimers.add(
        Timer(Duration(milliseconds: ms), () {
          if (mounted && index == i && playing) {
            setState(() => cueMillis = ms);
          }
        }),
      );
    }
    _timer = Timer(Duration(milliseconds: sequence.duration), () {
      if (mounted) {
        if (index + 1 < widget.beats.length) {
          seek(index + 1, play: true);
        } else {
          seek(index);
        }
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    cancelCues();
    widget.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n, c = context.ui, d = widget.doc, p = widget.prefs;
    final snap = playing
        ? RpSequence(
            d,
            widget.beats[index],
          ).frame(d, d.visual(raw(index - 1)), cueMillis, index)
        : d.visual(raw(index));
    final beat = widget.beats[index];
    final actor = d.actors.where((a) => a.id == beat['actor']).firstOrNull;
    ImageProvider resolve(String _, String n) => widget.image(n);
    return SingleChildScrollView(
      child: Column(
        spacing: 10,
        children: [
          AspectRatio(
            aspectRatio: 1.85,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: ColoredBox(
                color: c.page,
                // Render the six-slot stage before scaling it into the dialog.
                child: FittedBox(
                  child: SizedBox(
                    width: 1184,
                    height: 640,
                    child: TextStoryCanvasFxStage(
                      storyId: d.id,
                      enabled: p.enableStageFx,
                      stageState: TextStoryStageState(
                        visualStage: snap,
                        bgFx: TextStageBgFx.fromName(d.atmosphere),
                      ),
                      backdropLayer: TextStudioVisualBackdropLayer(
                        storyId: d.id,
                        snapshot: snap,
                        backdrops: d.backgrounds,
                        displayMode: p.visualStageMode,
                        bgDim: p.visualBgDim,
                        imageResolver: resolve,
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          TextStudioVisualSpritesLayer(
                            storyId: d.id,
                            snapshot: snap,
                            entities: d.actors,
                            backdrops: d.backgrounds,
                            displayMode: p.visualStageMode,
                            livingMotion: p.visualLivingMotion,
                            envTintStrength: p.visualEnvTint,
                            composerHeight: 0,
                            imageResolver: resolve,
                            onSelectActor: null,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (actor != null)
            Text(actor.name, style: UiText.sans(13, color: c.muted)),
          SelectableText(
            beat.text,
            style: UiText.sans(15, color: c.ink, height: 1.55),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              UiBtn(
                onTap: index > 0 ? () => seek(index - 1) : null,
                children: const [Text('‹')],
              ),
              UiBtn(
                key: const Key('replay-play'),
                onTap: () => seek(
                  playing
                      ? index
                      : index == widget.beats.length - 1
                      ? 0
                      : index,
                  play: !playing,
                ),
                children: [Text(playing ? l.slideshow_pause : l.stageRpReplay)],
              ),
              Text('${index + 1} / ${widget.beats.length}'),
              UiBtn(
                key: const Key('replay-next'),
                onTap: index + 1 < widget.beats.length
                    ? () => seek(index + 1)
                    : null,
                children: [Text(l.stageRpNext)],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
