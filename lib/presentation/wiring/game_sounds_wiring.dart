import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

import '../../core/utils/localization_extension.dart';
import '../../data/models/game_project.dart';
import '../../data/services/game_narration.dart';
import '../../data/services/text_studio_soundscape_engine.dart';
import '../../data/services/work_library_service.dart';
import '../providers/text_studio/text_studio_provider.dart';
import '../providers/work_library_provider.dart';
import '../ui/kit/ui_studio_dialog.dart';
import '../ui/text_studio/text_studio_codex_assets_views.dart'
    show SceneSoundPicker, SceneSoundChoice;
import '../ui/game_workshop/game_sounds.dart';

final gameSoundsProvider = Provider<GameSounds>((ref) {
  final library = ref.watch(workLibraryProvider);
  final narrator = GameNarration(library);
  return (
    muted: () => library.preference('games.silent') == 1,
    mute: (bool value) => library.setPreference('games.silent', value ? 1 : 0),
    pick: (context, track, current) async {
      final pool = ref.read(textStudioControllerProvider).generalAssets;
      final sound = ref.read(textSoundscapeControllerProvider.notifier);
      final clip = await showStudioDialog<SceneSoundChoice>(
        context: context,
        builder: (_) => Consumer(
          builder: (ctx, reader, _) => SceneSoundPicker(
            pool: pool,
            track: track,
            current: current,
            live: reader.watch(textSoundscapeControllerProvider),
            builtin: sound.auditionBuiltinSound,
            custom: sound.auditionCustomEntry,
            stop: sound.stopPreview,
            peaks: sound.soundPeaks,
          ),
        ),
      );
      await sound.stopPreview();
      if (clip == null || !context.mounted) return null;
      final source = clip.source;
      final failure = context.l10n.gwSoundFailed;
      try {
        if (source == null) {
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
        }
        final Uint8List bytes;
        if (clip.asset) {
          bytes = Uint8List.sublistView(await rootBundle.load(source));
        } else {
          final file = await sound.resolveAudioPath(source);
          if (file == null) throw FileSystemException('Missing audio', source);
          bytes = await File(file).readAsBytes();
        }
        final key = await library.storeAudio(
          bytes,
          path.extension(source).substring(1),
        );
        return (id: key, name: clip.name);
      } on FileSystemException {
        if (context.mounted) showStudioNotice(context, failure);
      } on FormatException {
        if (context.mounted) showStudioNotice(context, failure);
      }
      return null;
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
