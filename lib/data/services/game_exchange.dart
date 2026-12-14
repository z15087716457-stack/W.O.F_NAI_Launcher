part of 'work_library_service.dart';

/// The file boundary owns format checks. Never extract filenames as paths.
/// The recipient installs only the assets referenced by the public edition.
const _gameFormat = 'wof-game/1';

Future<GamePackage> _packEdition(
  String source,
  int edition,
  Map<String, File> images,
  Map<String, File> audio,
) => Isolate.run(() async {
  final archive = Archive();
  void add(String name, Uint8List bytes) {
    archive.addFile(ArchiveFile(name, bytes.length, bytes)..compress = false);
  }

  final mapped = <String, String>{};
  final pictures = <String, Uint8List>{}, clips = <String, Uint8List>{};
  Future<Uint8List> read(MapEntry<String, File> file) async {
    if (!await file.value.exists()) throw PackageIssue.incomplete;
    final data = await file.value.readAsBytes();
    if (sha256.convert(data).toString() != file.key.split('.').first) {
      throw PackageIssue.incomplete;
    }
    return data;
  }

  for (final asset in images.entries) {
    final cleaned = await ImageShareSanitizer.sanitizeForShare(
      await read(asset),
      fileName: 'image.jpg',
    );
    final id = sha256.convert(cleaned.bytes).toString();
    mapped[asset.key] = id;
    pictures[id] = cleaned.bytes;
  }
  for (final asset in audio.entries) {
    clips[asset.key] = await read(asset);
  }
  final game = GameProject.decode(source);
  game.jacket.updateAll((_, id) => mapped[id]!);
  if (game.world case final world?) {
    for (final (i, entry) in world.entries.indexed) {
      if (entry.illustration case final id?) {
        world.entries[i] = entry.copyWith(illustration: mapped[id]!);
      }
    }
  }
  for (final page in game.pages) {
    page.art = mapped[page.art];
    page.portrait = mapped[page.portrait];
    page.expression = mapped[page.expression];
    for (final choice in page.choices) {
      choice.art = mapped[choice.art];
    }
  }
  // A script can nest art references in its own schema, e.g. a product list.
  if (game.program case final program?) {
    dynamic remap(dynamic value) {
      if (value is String && value.startsWith('art:')) {
        final id = mapped[value.substring(4)];
        if (id != null) return 'art:$id';
      } else if (value is Map) {
        value.updateAll((_, child) => remap(child));
      } else if (value is List) {
        for (var i = 0; i < value.length; i++) {
          value[i] = remap(value[i]);
        }
      }
      return value;
    }

    remap(program.settings);
    remap(program.initial);
  }
  add(
    'game.json',
    utf8.encode(
      jsonEncode({
        'format': _gameFormat,
        'edition': edition,
        'game': jsonDecode(game.encode()),
      }),
    ),
  );
  for (final asset in pictures.entries) {
    add('images/${asset.key}', asset.value);
  }
  for (final asset in clips.entries) {
    add('sound/${asset.key}', asset.value);
  }
  final bytes = Uint8List.fromList(ZipEncoder().encode(archive)!);
  return GamePackage(game, edition, bytes, pictures, clips);
});

Future<GamePackage> readGamePackage(Uint8List bytes) =>
    Isolate.run(() {
      final archive = ZipDecoder().decodeBytes(bytes, verify: true);
      Uint8List get(String name) {
        final item = archive.findFile(name);
        if (item == null || !item.isFile || item.size == 0) {
          throw PackageIssue.invalid;
        }
        return item.content as Uint8List;
      }

      final header = jsonDecode(utf8.decode(get('game.json')));
      if (header['format'] != _gameFormat) throw PackageIssue.version;
      final int edition = header['edition'];
      final public = jsonEncode(header['game']);
      final game = GameProject.decode(public);
      if (edition < 1 ||
          game.id.trim().isEmpty ||
          !game.playable ||
          game.encode() != public) {
        throw PackageIssue.invalid;
      }
      Map<String, Uint8List> media(String dir, Iterable<String> ids) {
        final found = <String, Uint8List>{};
        for (final id in ids.toSet()) {
          final data = get('$dir/$id');
          if (sha256.convert(data).toString() != id.split('.').first) {
            throw PackageIssue.invalid;
          }
          found[id] = data;
        }
        return found;
      }

      final images = media('images', game.artworkIds),
          audio = media('sound', game.soundIds);
      if (archive.length != 1 + images.length + audio.length) {
        throw PackageIssue.invalid;
      }
      return GamePackage(game, edition, bytes, images, audio);
    }).onError(
      (error, _) => throw error is PackageIssue ? error : PackageIssue.invalid,
    );

extension GameExchange on WorkLibraryService {
  /// Capture a public snapshot synchronously. Sanitising and encoding can be
  /// slow for illustrations so the result is independent of subsequent edits.
  Future<GamePackage> packGame(GameProject game, int edition) {
    if (!game.playable) throw PackageIssue.incomplete;
    return _packEdition(
      game.encode(),
      edition,
      {for (final id in game.artworkIds) id: artwork(id)},
      {for (final id in game.soundIds) id: audioFile(id)},
    );
  }

  GameImport inspectPackage(GamePackage bundle) {
    final id = bundle.game.id;
    if (find(WorkKind.adventure, (project: id, node: 'game')) != null ||
        find(WorkKind.adventure, (project: id, node: '')) != null ||
        _db.select('SELECT id FROM game_draft WHERE id=?', [id]).isNotEmpty) {
      return GameImport.author;
    }
    final current = find(WorkKind.adventure, (project: id, node: 'package'));
    if (current == null) return GameImport.fresh;
    if (current.edition > bundle.edition) return GameImport.older;
    if (current.edition < bundle.edition) return GameImport.upgrade;
    return _edition(current.id, current.edition) == bundle.game.encode()
        ? GameImport.installed
        : GameImport.conflict;
  }

  Future<LibraryWork> installGame(GamePackage bundle) async {
    if (bundle.game.program != null && !Platform.isWindows) {
      throw PackageIssue.platform;
    }
    void checkVersion() {
      final status = inspectPackage(bundle);
      if (status == GameImport.older ||
          status == GameImport.conflict ||
          status == GameImport.author) {
        throw PackageIssue.changed;
      }
    }

    checkVersion();
    final files = <File, Uint8List>{
      for (final asset in bundle.images.entries)
        artwork(asset.key): asset.value,
      for (final asset in bundle.audio.entries)
        audioFile(asset.key): asset.value,
    };
    for (final entry in files.entries) {
      final file = entry.key;
      if (await file.exists() &&
          sha256.convert(await file.readAsBytes()).toString() ==
              p.basenameWithoutExtension(file.path)) {
        continue;
      }
      await file.parent.create(recursive: true);
      await file.writeAsBytes(entry.value, flush: true);
    }
    return _transaction(() {
      checkVersion();
      return _installEdition(bundle.game, bundle.edition, 'package');
    });
  }
}
