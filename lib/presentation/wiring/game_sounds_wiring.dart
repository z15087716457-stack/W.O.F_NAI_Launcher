import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/game_project.dart';
import '../../data/services/game_narration.dart';
import '../../data/services/text_studio_soundscape_engine.dart';
import '../../data/services/work_library_service.dart';
import '../providers/work_library_provider.dart';
import '../ui/game_workshop/game_sounds.dart';

final gameSoundsProvider = Provider<GameSounds>((ref) {
  final library = ref.watch(workLibraryProvider);
  final narrator = GameNarration(library);
  return (
    muted: () => library.preference('games.silent') == 1,
    mute: (bool value) => library.setPreference('games.silent', value ? 1 : 0),
    pick: () async {
      final files = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: GameLibrary.audioTypes,
      );
      final file = files?.files.single;
      if (file == null || file.size == 0) return null;
      final asset = await library.storeAudio(
        file.bytes ?? await File(file.path!).readAsBytes(),
        file.extension!,
      );
      return (id: asset, name: file.name);
    },
    create: () => GamePerformanceAudio((track, id, line) async {
      final file = id == null
          ? await narrator.render(line)
          : library.audioFile(id);
      if (file == null || !await file.exists()) return null;
      final backend = ref.read(textSoundscapeBackendProvider);
      return backend is SoLoudTextSoundscapeBackend
          ? backend.loadGameTrack(track, file.path)
          : null;
    }),
  );
});
