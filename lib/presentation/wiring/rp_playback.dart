import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/utils/localization_extension.dart';
import '../../data/models/rp_project.dart';
import '../../data/models/text_studio/text_narrative_stage_parser.dart';
import '../../data/services/text_studio_soundscape_engine.dart';
import '../../data/services/work_library_service.dart';

/// One cancellable audio owner per preview, independent of playthrough saves.
class RpPlayback {
  RpPlayback(this.context, this.library, this.sound);
  final BuildContext context;
  final WorkLibraryService library;
  final TextSoundscapeController sound;
  bool get mounted => context.mounted;
  int audioEpoch = 0;
  final audioId = 'preview_${rpId()}';
  bool hasAudio = false;

  void stop() {
    ++audioEpoch;
    if (!hasAudio) return;
    hasAudio = false;
    sound.bindPreviewFiles(audioId, null);
    unawaited(sound.stopPreview());
    unawaited(sound.stopBgm(fadeMs: 60));
    unawaited(sound.stopAllAmb(fadeMs: 60));
    if (mounted) sound.setSuspended(true);
  }

  Future<void> play(RpProject project, String raw, RpBeat? beat) async {
    final current = ++audioEpoch;
    try {
      hasAudio = true;
      sound.bindPreviewFiles(audioId, {
        for (final track in project.audio)
          track.fileName: library.rpMedia(track.fileName).path,
      });
      if (!mounted || current != audioEpoch) return;
      sound.setSuspended(false);
      if (beat != null) sound.beginTurnAudioGuard('$audioId-$current');
      await sound.syncStoryContext(
        storyId: audioId,
        customEntries: project.audio,
      );
      if (!mounted || current != audioEpoch) return;
      final parsed = TextNarrativeStageParser.parse(raw);
      final audio = parsed.blocks
          .expand((b) => b.ops)
          .whereType<TextStageAudioOp>();
      if (beat == null) {
        final op = audio.firstOrNull;
        final id = switch (op) {
          TextStageBgmOp() => op.id,
          TextStageAmbOp() => op.id,
          TextStageSfxOp() => op.id,
          _ => '',
        };
        final custom = project.audio
            .where((v) => v.customRef == id)
            .firstOrNull;
        if (custom != null) {
          await sound.auditionCustomEntry(custom, storyId: audioId);
        } else if (id.isNotEmpty) {
          await sound.auditionBuiltinSound(id);
        }
        return;
      }
      final markup = beat.markup(project.actors);
      final prior = raw.endsWith(markup)
          ? raw.substring(0, raw.length - markup.length)
          : '';
      final clock = Stopwatch()..start();
      await sound.applyAmbSnapshot(
        TextNarrativeStageParser.extractFinalAmbSnapshot(prior),
        fadeMs: 240,
      );
      if (!mounted || current != audioEpoch) return;
      await sound.applyBgmSnapshot(
        TextNarrativeStageParser.extractFinalBgm(prior),
        fadeMs: 240,
      );
      for (final cue in RpSequence(project, beat).events) {
        final action = cue.op;
        if (action is! TextStageAudioOp) continue;
        final delay = cue.ms - clock.elapsedMilliseconds;
        if (delay > 0) {
          await Future<void>.delayed(Duration(milliseconds: delay));
        }
        if (!mounted || current != audioEpoch) return;
        if (action is TextStageBgmOp) {
          await sound.playBgm(
            action.id,
            vol: action.vol,
            fadeMs: action.fadeMs,
            off: action.off,
          );
          continue;
        }
        if (action is TextStageAmbOp) {
          await sound.setAmbLayer(
            action.id,
            vol: action.vol,
            fadeMs: action.fadeMs,
            filter: action.filter,
            pan: action.pan,
            pitch: action.pitch,
            off: action.off,
          );
          continue;
        }
        if (action is! TextStageSfxOp) continue;
        await sound.playSfx(
          action.id,
          vol: action.vol,
          filter: action.filter,
          pitch: action.pitch,
          pan: action.pan,
        );
      }
    } on Object catch (e) {
      if (context.mounted && current == audioEpoch) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${context.l10n.gwSoundFailed} · $e')),
        );
      }
    }
  }
}
