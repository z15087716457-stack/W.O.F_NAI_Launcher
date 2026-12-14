part of 'game_project.dart';

enum GameTrack {
  music,
  atmosphere,
  effect,
  voice;

  bool get loop => this == music || this == atmosphere;
}

typedef StartTrack = void Function() Function();
typedef LoadTrack =
    Future<StartTrack?> Function(GameTrack channel, String? asset, String line);

/// A performance is local to one player or one rehearsal. A restored visit
/// restarts its loops only. Its one-shot cues have already happened.
class GamePerformanceAudio {
  GamePerformanceAudio(this.load);
  final LoadTrack load;
  final _playing = <GameTrack, ({String? source, void Function() stop})>{};
  final _pending = <GameTrack, Object>{};
  bool muted = false;
  bool disposed = false;
  void _stop(GameTrack track) {
    _pending.remove(track);
    _playing.remove(track)?.stop();
  }

  void skip() {
    _stop(GameTrack.effect);
    _stop(GameTrack.voice);
  }

  void pause() {
    for (final key in GameTrack.values) {
      _stop(key);
    }
  }

  void dispose() {
    disposed = true;
    pause();
  }

  Future<bool> play(
    GameScene scene, {
    bool enter = true,
    GameTrack? solo,
  }) async {
    if (disposed) return false;
    if (muted) {
      pause();
      return true;
    }
    Future<bool> playOne(GameTrack track) async {
      final file = scene.sounds[track];
      final speech =
          track == GameTrack.voice &&
          file == null &&
          scene.narrate &&
          scene.body.trim().isNotEmpty;
      if (track.loop && file != null && _playing[track]?.source == file) {
        return true;
      }
      _stop(track);
      if ((file == null && !speech) || (!enter && !track.loop)) return true;
      final ticket = _pending[track] = Object();
      final start = await load(track, file, speech ? scene.body : '');
      if (_pending[track] != ticket) return true;
      _pending.remove(track);
      if (start == null) return false;
      _playing[track] = (source: file, stop: start());
      return true;
    }

    if (solo != null) {
      pause();
      return playOne(solo);
    }
    return (await Future.wait(GameTrack.values.map(playOne))).every((e) => e);
  }
}
