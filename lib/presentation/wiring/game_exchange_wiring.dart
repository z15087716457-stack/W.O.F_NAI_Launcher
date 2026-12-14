import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/file_name_sanitizer.dart';
import '../../data/models/game_package.dart';
import '../../data/models/game_project.dart';
import '../../data/services/work_library_service.dart';
import '../providers/tips_provider.dart';
import '../providers/work_library_provider.dart';
import '../ui/work_library/game_transfer.dart';

typedef GameFiles = ({
  Future<Uint8List?> Function() open,
  Future<bool> Function(String name, Uint8List data) save,
});

final gameFilesProvider = Provider<GameFiles>(
  (_) => (
    open: () async {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['wofgame'],
      );
      final path = result?.files.single.path;
      if (path == null) return null;
      return File(path).readAsBytes();
    },
    save: (name, bytes) async {
      final mobile = Platform.isAndroid || Platform.isIOS;
      final path = await FilePicker.platform.saveFile(
        fileName: name,
        type: FileType.custom,
        allowedExtensions: ['wofgame'],
        bytes: mobile ? bytes : null,
      );
      if (path == null) return false;
      if (!mobile) await File(path).writeAsBytes(bytes, flush: true);
      return true;
    },
  ),
);

Future<bool> shareGame(
  BuildContext context,
  WidgetRef ref,
  GameProject project,
) async {
  final library = ref.read(workLibraryProvider),
      files = ref.read(gameFilesProvider);
  final snapshot = GameProject.decode(
    project.encode(draft: true),
    revision: project.revision,
  );
  final journal = ref.read(tipJournalProvider);
  final release = library.releaseFor(snapshot);
  final result = await showGamePackage(
    context,
    package: () => library.packGame(snapshot, release.edition),
    publish: release.publish,
    confirm: (data) async {
      if (library.draft(snapshot.id).revision != snapshot.revision) {
        throw PackageIssue.changed;
      }
      final title = FileNameSanitizer.sanitize(snapshot.title, maxLength: 96);
      try {
        if (!await files.save('$title-v${data.edition}.wofgame', data.bytes)) {
          return null;
        }
        return library.publishGame(snapshot);
      } on StateError {
        throw PackageIssue.changed;
      } on FileSystemException {
        throw PackageIssue.write;
      } on PlatformException {
        throw PackageIssue.write;
      }
    },
  );
  if (result != null && release.publish) journal.published(game: true);
  return result != null;
}

Future<GameDelivery?> importLibraryGame(
  BuildContext context,
  WidgetRef ref,
) async {
  final library = ref.read(workLibraryProvider),
      files = ref.read(gameFilesProvider);
  Uint8List? bytes;
  try {
    bytes = await files.open();
    if (bytes == null) return null;
  } on FileSystemException {
    bytes = null;
  } on PlatformException {
    bytes = null;
  }
  if (!context.mounted) return null;
  return showGamePackage(
    context,
    package: () async {
      if (bytes == null) throw PackageIssue.read;
      final bundle = await readGamePackage(bytes);
      if (bundle.game.program != null && !Platform.isWindows) {
        throw PackageIssue.platform;
      }
      return bundle;
    },
    inspect: library.inspectPackage,
    confirm: (bundle) async {
      try {
        return await library.installGame(bundle);
      } on FileSystemException {
        throw PackageIssue.write;
      }
    },
  );
}
