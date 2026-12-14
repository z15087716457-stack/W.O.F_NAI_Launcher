import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;
import 'package:uuid/uuid.dart';

import '../../core/utils/file_name_sanitizer.dart';
import '../../data/services/text_studio_soundscape_engine.dart';
import '../../data/models/game_project.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../../data/services/sillytavern_interop_service.dart';
import '../../data/services/text_studio_storage_service.dart';
import '../../data/services/work_library_service.dart';
import '../providers/text_studio/text_studio_provider.dart';
import '../providers/work_library_provider.dart';
import '../ui/world/world_shelf.dart';
import 'library_image.dart';
import 'lazy_bytes_image.dart';

typedef WorldBookFiles = ({
  Future<String?> Function() open,
  Future<bool> Function(String title, String content) save,
});

final worldBookFilesProvider = Provider<WorldBookFiles>(
  (_) => (
    open: () async {
      final file = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['lorebook', 'json'],
        withData: true,
      );
      if (file == null) return null;
      final source = file.files.single;
      return source.bytes == null
          ? File(source.path!).readAsString()
          : utf8.decode(source.bytes!);
    },
    save: (name, content) async {
      final mobile = Platform.isAndroid || Platform.isIOS;
      final file = await FilePicker.platform.saveFile(
        fileName: '${FileNameSanitizer.sanitize(name, maxLength: 96)}.lorebook',
        allowedExtensions: ['lorebook', 'json'],
        type: FileType.custom,
        bytes: mobile ? utf8.encode(content) : null,
      );
      if (file == null) return false;
      if (!mobile) await File(file).writeAsString(content, flush: true);
      return true;
    },
  ),
);

WorldShelf worldShelf(
  BuildContext context,
  WidgetRef ref, {
  ValueChanged<String>? openBook,
}) {
  final library = ref.read(workLibraryProvider);
  final files = ref.read(worldBookFilesProvider);
  final controller = ref.read(textStudioControllerProvider.notifier);
  TextStudioState studio() => ref.read(textStudioControllerProvider);
  List<TextLorebookEntry> rows(String id) => [
    for (final e in studio().lorebooks)
      if (e.groupId == id) e,
  ];
  File? avatar(TextPersona person) {
    final source = person.resolveAvatarRender().bodyRef;
    if (source == null) return null;
    if (path.isAbsolute(source)) return File(source);
    final key = TextPersona.parseAssetRef(source);
    final root = studio().storageRootPath;
    if (key == null || root == null) return null;
    return File(
      path.join(
        root,
        'personas',
        TextStudioStorageService.sanitizeId(key.personaId),
        path.basename(key.fileName),
      ),
    );
  }

  return WorldShelf(
    groups: () => studio().lorebookGroups,
    people: () => studio().personas,
    recent: () => studio().activeStory,
    rows: rows,
    record: controller.saveWorldBook,
    image: (id) => FileImage(library.artwork(id)),
    attach: () async {
      final bytes = await pickLibraryImage(context);
      return bytes == null ? null : library.storeArtwork(bytes);
    },
    portrait: (person) => switch (avatar(person)) {
      final file? => LazyBytesImage.file(file),
      null => null,
    },
    loadPortrait: (person) async {
      final file = avatar(person);
      if (file == null || !await file.exists()) return null;
      return library.storeArtwork(await file.readAsBytes());
    },
    open: ({book, cast = false}) {
      if (book != null) openBook?.call('group:$book');
      ref.read(textStudioSubPageProvider.notifier).state = cast
          ? TextStudioSubPage.characters
          : TextStudioSubPage.lorebook;
    },
    importFile: () async {
      final raw = await files.open();
      if (raw == null) return null;
      final doc = SillyTavernInteropService.readBook(
        raw,
        idGenerator: () => 'lore_${const Uuid().v4()}',
      );
      if (doc.world.entries.isEmpty) {
        throw const FormatException('Empty lorebook');
      }
      return doc.world;
    },
    exportFile: (name, book) => files.save(name, book.exportBook(name)),
    projects: library.drafts,
    assignBackdrop: (project, scene, source) async {
      final storage = ref.read(textStudioStorageServiceProvider);
      final book = TextWorldAssetRef.parseWorldRef(source);
      final dir = book == null
          ? await storage.resolveGeneralStageAssetsDir()
          : await storage.resolveWorldStageAssetsDir(book.groupId);
      final name = book?.fileName ?? TextWorldAssetRef.parseGeneralRef(source)!;
      final file = File(path.join(dir.path, path.basename(name)));
      scene.art = await library.storeArtwork(await file.readAsBytes());
      return library.saveDraft(project);
    },
    assignSound: (project, scene, clip) async {
      final source = clip.source;
      final bytes = clip.asset
          ? Uint8List.sublistView(await rootBundle.load(source))
          : await File(
              (await ref
                  .read(textSoundscapeControllerProvider.notifier)
                  .resolveAudioPath(source))!,
            ).readAsBytes();
      final key = await library.storeAudio(
        bytes,
        path.extension(source).substring(1),
      );
      scene.sounds[clip.track] = key;
      scene.clipNames[key] = clip.name;
      return library.saveDraft(project);
    },
    link: (id, group) {
      final draft = library.draft(id);
      (draft.world ??= GameWorld()).mount(group, rows(group.id));
      return library.saveDraft(draft);
    },
    loose: controller.saveLooseWorld,
    reassign: (ids, group) =>
        controller.batchMoveLorebooks(ids, groupId: group),
    savePersona: (e) => controller
        .createPersona(
          name: e.name,
          description: e.biography,
          speechStyle: e.profile['tone'] ?? '',
          povHint: e.profile['perspective'] ?? '',
          visualPrompt: e.profile['appearance'] ?? '',
        )
        .id,
    create: (group) {
      final book = GameWorld(categories: group.lorebookCategories)
        ..mount(group, rows(group.id));
      final project = GameProject.blank(group.name)
        ..world = book
        ..description = group.description;
      library.saveDraft(project);
      ref.read(gameProjectIdProvider.notifier).state = project.id;
      ref.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.workshop;
    },
  );
}
