import 'package:flutter/material.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/models/game_project.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';

typedef GameSounds = ({
  GamePerformanceAudio Function() create,
  Future<({String id, String name})?> Function(
    BuildContext context,
    GameTrack track,
    String? current,
  )
  pick,
  bool Function() muted,
  ValueChanged<bool> mute,
});

const soundWaveGlyph = 'M3 10v4M7 7v10M12 3v18M17 6v12M21 9v6';
const _volume = 'M3 9h4l5-4v14l-5-4H3zM16 9q3 3 0 6M19 6q6 6 0 12';
const _quiet = 'M3 9h4l5-4v14l-5-4H3zM16 10l5 5M21 10l-5 5';

String gameTrackTitle(BuildContext ctx, GameTrack track) {
  final l = ctx.l10n;
  return switch (track) {
    GameTrack.music => l.gwAudioMusic,
    GameTrack.atmosphere => l.gwAudioAmb,
    GameTrack.effect => l.gwAudioFx,
    GameTrack.voice => l.gwAudioVoice,
  };
}

class GameSoundControls extends StatefulWidget {
  const GameSoundControls({
    super.key,
    required this.sounds,
    required this.scene,
    required this.entering,
    required this.visit,
    this.rehearsal = false,
    this.paused = false,
  });
  final GameSounds sounds;
  final GameScene scene;
  final bool entering, rehearsal, paused;
  final int visit;
  @override
  State<GameSoundControls> createState() => _GameSoundControlsState();
}

class _GameSoundControlsState extends State<GameSoundControls> {
  late final mixer = widget.sounds.create()..muted = widget.sounds.muted();
  bool missing = false;
  bool? visible;
  int revision = 0;

  void play(bool entering, {GameTrack? solo}) {
    final version = ++revision;
    if (visible == false || widget.paused) {
      mixer.pause();
      return;
    }
    mixer.play(widget.scene, enter: entering, solo: solo).then((ok) {
      if (mounted && version == revision) setState(() => missing = !ok);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.valuesOf(context).enabled;
    if (active == visible) return;
    final opening = visible == null;
    visible = active;
    if (widget.rehearsal && active) return;
    play(opening && widget.entering);
  }

  @override
  void didUpdateWidget(GameSoundControls old) {
    super.didUpdateWidget(old);
    if (widget.rehearsal && old.visit != widget.visit) {
      mixer.pause();
      revision++;
      missing = false;
      return;
    }
    if (old.visit != widget.visit || old.paused != widget.paused) {
      play(old.visit != widget.visit && widget.entering);
    }
  }

  @override
  void dispose() {
    mixer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n, c = context.ui;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        UiBtn(
          key: const Key('sound-play'),
          tone: widget.rehearsal ? UiBtnTone.normal : UiBtnTone.ghost,
          size: UiBtnSize.small,
          onTap: mixer.muted ? null : () => play(true),
          children: [
            const UiGlyph(soundWaveGlyph),
            Text(widget.rehearsal ? l.gwAudioPreview : l.gwAudioRepeat),
          ],
        ),
        UiIconButton(
          key: const Key('sound-skip'),
          glyph: UiGlyphs.stop,
          tooltip: l.gwAudioStop,
          onPressed: () {
            if (widget.rehearsal) {
              mixer.pause();
            } else {
              mixer.skip();
            }
          },
        ),
        UiIconButton(
          key: const Key('sound-mute'),
          glyph: mixer.muted ? _quiet : _volume,
          tooltip: mixer.muted ? l.gwAudioWake : l.gwAudioMute,
          onPressed: () {
            setState(() => mixer.muted = !mixer.muted);
            widget.sounds.mute(mixer.muted);
            if (widget.rehearsal) {
              mixer.pause();
            } else {
              play(false);
            }
          },
        ),
        if (missing && !mixer.muted)
          Text(l.gwAudioMissing, style: UiText.sans(11.5, color: c.goldInk)),
        if (mixer.muted)
          Text(l.gwAudioMuted, style: UiText.sans(11.5, color: c.muted)),
      ],
    );
  }
}

Future<void> editSceneSounds(
  BuildContext context,
  GameScene scene,
  GameSounds sounds,
  void Function(VoidCallback) edit,
) async {
  final l = context.l10n, c = context.ui;
  int revision = 0;
  final player = GlobalKey<_GameSoundControlsState>();
  await showStudioDialog<void>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (ctx, change) {
        void update(VoidCallback callback) => change(() {
          edit(callback);
          revision++;
        });
        Widget trackRow(GameTrack track) {
          final id = scene.sounds[track], assigned = id != null;
          final icon = switch (track) {
            GameTrack.music =>
              'M9 18V5l11-2v13M9 9l11-2M9 18a3 2.5 0 1 1-6 0 3 2.5 0 0 1 6 0M20 16a3 2.5 0 1 1-6 0 3 2.5 0 0 1 6 0',
            GameTrack.atmosphere =>
              'M3 12h15a3 3 0 1 0-3-3M4 8h5a2.5 2.5 0 1 0-2.5-2.5M5 16h10a2.5 2.5 0 1 1-2.5 2.5',
            GameTrack.effect => soundWaveGlyph,
            GameTrack.voice =>
              'M9 6a3 3 0 0 1 6 0v6a3 3 0 0 1-6 0zM5 11a7 7 0 0 0 14 0M12 18v3M9 21h6',
          };
          Future<void> load() async {
            player.currentState?.mixer.pause();
            final asset = await sounds.pick(
              ctx,
              track,
              id == null ? null : scene.clipNames[id] ?? id,
            );
            if (ctx.mounted && asset != null) {
              update(() {
                scene.sounds[track] = asset.id;
                scene.clipNames[asset.id] = asset.name;
              });
            }
          }

          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Container(
              padding: const EdgeInsets.fromLTRB(11, 8, 8, 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: c.line),
                color: assigned ? c.control : c.card,
              ),
              child: Row(
                spacing: 7,
                children: [
                  UiGlyph(
                    icon,
                    color: assigned ? c.goldInk : c.muted,
                    size: 17,
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Text(
                          gameTrackTitle(ctx, track),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(
                            13,
                            weight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                        if (id != null)
                          Text(
                            scene.clipNames[id] ??
                                id.split('.').last.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(12, color: c.muted),
                          ),
                      ],
                    ),
                  ),
                  if (assigned) ...[
                    UiIconBox(
                      key: Key('sound-solo-${track.name}'),
                      glyph: UiGlyphs.play,
                      tooltip: l.gwAudioSolo,
                      onTap: () => player.currentState?.play(true, solo: track),
                    ),
                    UiBtn(
                      key: Key('sound-load-${track.name}'),
                      tone: UiBtnTone.ghost,
                      size: UiBtnSize.small,
                      tooltip: l.gwReplaceTrack,
                      onTap: load,
                      children: [
                        const UiGlyph(UiGlyphs.refresh),
                        if (MediaQuery.sizeOf(ctx).width > 430)
                          Text(l.gwReplaceTrack),
                      ],
                    ),
                    UiIconBox(
                      glyph: UiGlyphs.close,
                      tooltip: l.gwAudioRemove,
                      onTap: () => update(() => scene.sounds.remove(track)),
                    ),
                  ] else
                    UiBtn(
                      key: Key('sound-load-${track.name}'),
                      tone: UiBtnTone.ghost,
                      size: UiBtnSize.small,
                      tooltip: l.gwAddTrack,
                      onTap: load,
                      children: [
                        const UiGlyph(UiGlyphs.plus),
                        if (MediaQuery.sizeOf(ctx).width > 430)
                          Text(l.gwAddTrack),
                      ],
                    ),
                ],
              ),
            ),
          );
        }

        return StudioDialogFrame(
          title: l.gwSoundLab,
          subtitle: scene.name,
          glyph: soundWaveGlyph,
          width: 555,
          body: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final track in GameTrack.values) trackRow(track),
                Divider(height: 26, color: c.line),
                UiPressable(
                  onTap: () => update(() => scene.narrate = !scene.narrate),
                  builder: (_, _) => Row(
                    children: [
                      Expanded(
                        child: Text(
                          l.gwAudioSpeech,
                          style: UiText.sans(13, color: c.ink),
                        ),
                      ),
                      UiSwitch(value: scene.narrate, activeColor: c.goldInk),
                    ],
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  l.gwAudioVoiceHint,
                  style: UiText.sans(12, color: c.muted),
                ),
                if (scene.body.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    scene.body,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(13, color: c.ink, height: 1.65),
                  ),
                ],
                if (scene.hasAudio) ...[
                  const SizedBox(height: 14),
                  GameSoundControls(
                    key: player,
                    sounds: sounds,
                    scene: scene,
                    entering: false,
                    visit: revision,
                    rehearsal: true,
                  ),
                ],
                const SizedBox(height: 11),
                Text(l.gwAudioIntro, style: UiText.sans(11.5, color: c.faint)),
              ],
            ),
          ),
          actions: [
            UiBtn(
              tone: UiBtnTone.solid,
              onTap: () => Navigator.pop(dialog),
              children: [Text(l.common_confirm)],
            ),
          ],
        );
      },
    ),
  );
}
