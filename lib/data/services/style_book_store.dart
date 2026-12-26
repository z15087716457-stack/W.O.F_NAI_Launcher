import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/enums/precise_ref_type.dart';
import '../models/image/image_params.dart';
import '../models/style_explore/style_book.dart';
import '../models/vibe/vibe_reference.dart';

typedef _Json = Map<String, dynamic>;

/// A private manifest, separate from the previous generation-based runs.
/// Images are loaded on demand. A scene and its references are shared by all
/// frames that used it. Always publish media before replacing the manifest.
class StyleBookStore {
  StyleBookStore(this.directory);
  final Directory directory;
  final _assets = Expando<String>();
  static final _managedIdPattern = RegExp(r'^[a-f0-9-]{36}$');
  static bool _isManagedId(String id) => _managedIdPattern.hasMatch(id);

  File get _manifest => File(p.join(directory.path, 'book.json'));
  File _file(String id) {
    if (!_isManagedId(id)) {
      throw const FormatException('Invalid media ID');
    }
    return File(p.join(directory.path, '$id.bin'));
  }

  /// Collects managed media IDs owned directly by manifest slots (`source`,
  /// `precise`, `vibes`, `custom`, `archive`, `history`). Block preview paths
  /// are only added when [includeBlockPreviews] is true (protection-only).
  static Set<String> _collectReferencedIds(
    _Json data, {
    bool includeBlockPreviews = true,
  }) {
    final ids = <String>{};
    void add(Object? value) {
      if (value is String && _isManagedId(value)) ids.add(value);
    }

    final scenes = data['scenes'];
    if (scenes is List) {
      for (final rawScene in scenes) {
        if (rawScene is! Map) continue;
        add(rawScene['source']);
        final precise = rawScene['precise'];
        if (precise is List) {
          for (final ref in precise) {
            if (ref is Map) add(ref['image']);
          }
        }
        final vibes = rawScene['vibes'];
        if (vibes is List) {
          for (final ref in vibes) {
            if (ref is Map) add(ref['raw']);
          }
        }
      }
    }
    final libraries = data['libraries'];
    if (libraries is List) {
      for (final rawLib in libraries) {
        if (rawLib is! Map) continue;
        add(rawLib['custom']);
        if (includeBlockPreviews) {
          final blocks = rawLib['blocks'];
          if (blocks is List) {
            for (final block in blocks) {
              if (block is! Map) continue;
              if (block['preview'] case final String path) {
                add(p.basenameWithoutExtension(path).toLowerCase());
              }
            }
          }
        }
        for (final key in const ['archive', 'history']) {
          final entries = rawLib[key];
          if (entries is List) {
            for (final entry in entries) {
              if (entry is Map) add(entry['image']);
            }
          }
        }
      }
    }
    return ids;
  }

  Future<StyleBook> load(String name) async {
    if (!await _manifest.exists()) return StyleBook.empty(name);
    return _decode(jsonDecode(await _manifest.readAsString()) as _Json);
  }

  Future<StyleBook> _decode(_Json data) async {
    if (data['version'] != 1 && data['version'] != 2) {
      throw const FormatException('Unsupported preference library');
    }
    final cache = <String, Uint8List>{};
    Future<Uint8List> read(String id) async {
      final bytes = cache[id] ??= await _file(id).readAsBytes();
      _assets[bytes] = id;
      return bytes;
    }

    StyleImage image(String id) => StyleImage.file(id, _file(id).path);
    final scenes = <StyleScene>[];
    for (final s in (data['scenes'] as List).cast<_Json>()) {
      final params = ImageParams.fromJson(s['params'] as _Json);
      final precise = <PreciseReference>[];
      for (final r in (s['precise'] as List).cast<_Json>()) {
        precise.add(
          PreciseReference(
            image: await read(r['image'] as String),
            type: PreciseRefType.values.byName(r['type'] as String),
            preferSameOutfit: r['same'] as bool?,
            enabled: r['enabled'] as bool,
            strength: (r['strength'] as num).toDouble(),
            fidelity: (r['fidelity'] as num).toDouble(),
          ),
        );
      }
      final vibes = <VibeReference>[];
      for (final r in (s['vibes'] as List).cast<_Json>()) {
        vibes.add(
          VibeReference.fromJson(r).copyWith(
            rawImageData: r['raw'] == null
                ? null
                : await read(r['raw'] as String),
          ),
        );
      }
      final chars = [
        for (final c in (s['roles'] as List).cast<_Json>())
          CharacterPrompt(
            prompt: c['prompt'] as String,
            negativePrompt: c['negative'] as String,
            position: c['grid'] as String?,
            positionX: (c['x'] as num?)?.toDouble(),
            positionY: (c['y'] as num?)?.toDouble(),
          ),
      ];
      scenes.add(
        StyleScene(
          params.copyWith(
            nSamples: 1,
            characters: chars,
            preciseReferences: precise,
            vibeReferencesV4: vibes,
            sourceImage: s['source'] == null
                ? null
                : await read(s['source'] as String),
          ),
          Set<int>.from(s['hidden'] as List),
          List<String>.from(s['names'] as List),
          s['sourceEnabled'] as bool,
        ),
      );
    }
    final libraries = <StyleLibrary>[];
    for (final item in (data['libraries'] as List).cast<_Json>()) {
      final lib =
          StyleLibrary(
              item['name'] as String,
              id: item['id'] as String,
              seed: item['seed'] as int,
            )
            ..mode = StyleMode.values.byName(item['mode'] as String)
            ..favoritesOnly = item['favorites'] == true
            ..clock = item['clock'] as int
            ..cursor = int.tryParse(item['rng'] as String? ?? '')
            ..firstId = item['first'] as String?
            ..cover = StyleCover.values.byName(item['cover'] as String)
            ..coverY = (item['align'] as num).toDouble()
            ..background = item['custom'] == null
                ? null
                : image(item['custom'] as String);
      lib.blocks.addAll(
        (item['blocks'] as List).cast<_Json>().map(StyleBlock.fromJson),
      );
      StyleFrame frame(_Json f, StyleSignal signal) => StyleFrame(
        signal,
        scenes[f['scene'] as int],
        image(f['image'] as String),
        f['seed'] as int,
        f['prompt'] as String,
      );
      if (data['version'] == 2) {
        for (final entry in (item['archive'] as List).cast<_Json>()) {
          final signal = StyleSignal.fromJson(entry['signal'] as _Json);
          if (entry.containsKey('image')) {
            lib.retained[lib.pastSignals.length] = frame(entry, signal);
          } else if (signal.vote == StyleVote.like) {
            throw const FormatException('Missing liked frame');
          }
          lib.pastSignals.add(signal);
        }
      }
      for (final f in (item['history'] as List).cast<_Json>()) {
        lib.history.add(frame(f, StyleSignal.fromJson(f['signal'] as _Json)));
      }
      libraries.add(lib);
    }
    return StyleBook(
      libraries,
      libraries.firstWhere(
        (l) => l.id == data['active'],
        orElse: () => libraries.first,
      ),
      scene: scenes.first,
    );
  }

  Future<void> _tail = Future.value();
  Future<void>? _startup;
  final _pendingRemoval = <String>{};

  Future<void> flush() => _tail;

  /// Shared by the deferred main-window startup and the first page load.
  /// A normal reload, route change or retry after success is not a new launch.
  Future<void> beginSession() => _startup ??= _enqueue(() async {
    try {
      if (!await _manifest.exists()) return;
      _pendingRemoval.addAll(await _rotateInBackground(directory.path));
    } catch (_) {
      _startup = null;
      rethrow;
    }
  });

  Future<void> save(StyleBook book) => _enqueue(() => _save(book));

  Future<void> _enqueue(Future<void> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.catchError((Object _) {});
    return result;
  }

  Future<void> _write(File target, List<int> bytes, {String? expected}) async {
    final tmp = File('${target.path}.tmp');
    if (await FileSystemEntity.isLink(tmp.path)) {
      throw const FileSystemException('Unexpected style temporary file link');
    }
    await tmp.writeAsBytes(bytes, flush: true);
    if (expected != null && await target.readAsString() != expected) {
      throw const FileSystemException(
        'Style preferences changed during cleanup',
      );
    }
    await tmp.rename(target.path);
  }

  // Large libraries can contain years of feedback. Do not decode them on
  // the UI thread or send the owning store's write queue to another isolate.
  static Future<Set<String>> _rotateInBackground(String path) =>
      Isolate.run(() => StyleBookStore(Directory(path))._rotate());

  Future<Set<String>> _rotate() async {
    if (await FileSystemEntity.type(directory.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        await FileSystemEntity.type(_manifest.path, followLinks: false) !=
            FileSystemEntityType.file) {
      throw const FileSystemException('Unexpected style library link');
    }
    final original = await _manifest.readAsString();
    final data = jsonDecode(original) as _Json;
    final libraries = (data['libraries'] as List).cast<_Json>();
    final retry = data['version'] == 2
        ? (data['pendingRemoval'] as List? ?? const []).cast<String>()
        : const <String>[];
    if (data['version'] == 2 &&
        retry.isEmpty &&
        libraries.every(
          (item) =>
              item['favorites'] == false &&
              (item['history'] as List).isEmpty &&
              !(item['archive'] as List).cast<_Json>().any(
                (e) =>
                    e.containsKey('image') &&
                    (e['signal'] as _Json)['vote'] != 'like',
              ),
        )) {
      return <String>{};
    }

    // Validate before any change. Edit the original JSON to preserve scene
    // settings and unknown fields without re-serializing a user's prompts.
    await _decode(data);
    final previousReferenced = _collectReferencedIds(
      data,
      includeBlockPreviews: false,
    );
    final remove = <String>{...retry, ...previousReferenced};
    final scenes = (data['scenes'] as List).cast<_Json>();
    final usedScenes = <int, int>{0: 0};
    for (final item in libraries) {
      final archive = <_Json>[];
      for (final entry in [
        if (data['version'] == 2) ...(item['archive'] as List).cast<_Json>(),
        ...(item['history'] as List).cast<_Json>(),
      ]) {
        if (entry['image'] case final String id) {
          if ((entry['signal'] as _Json)['vote'] != 'like') {
            remove.add(id);
            archive.add({'signal': entry['signal']});
            continue;
          }
          entry['scene'] = usedScenes.putIfAbsent(
            entry['scene'] as int,
            () => usedScenes.length,
          );
        }
        archive.add(entry);
      }
      item['archive'] = archive;
      item['history'] = [];
      item['favorites'] = false;
    }
    data['version'] = 2;
    data['scenes'] = [for (final index in usedScenes.keys) scenes[index]];
    // Re-compute live references AFTER dropping unliked frames and pruning
    // unused scenes so shared files stay protected and orphans are retired.
    final keep = _collectReferencedIds(data);
    remove.removeAll(keep);
    for (final id in remove) {
      _file(id); // Reject malformed IDs before publishing the new manifest.
    }
    data['pendingRemoval'] = remove.toList();
    final committed = jsonEncode(data);
    await _write(_manifest, utf8.encode(committed), expected: original);

    // Only unlink generated IDs explicitly retired by this manifest. Never
    // scan for orphans, recurse, follow links or remove shared reference files.
    final remaining = {...remove};
    for (final id in remove) {
      final file = _file(id);
      try {
        final type = await FileSystemEntity.type(file.path, followLinks: false);
        if (type == FileSystemEntityType.file) {
          await file.delete();
        } else if (type != FileSystemEntityType.notFound) {
          continue;
        }
        remaining.remove(id);
      } on FileSystemException {
        // Locked files stay journaled for the next launcher start.
      }
    }
    if (remove.length != remaining.length) {
      data['pendingRemoval'] = remaining.toList();
      await _write(
        _manifest,
        utf8.encode(jsonEncode(data)),
        expected: committed,
      );
    }
    return remaining;
  }

  Future<void> _save(StyleBook book) async {
    final pending = <String, Uint8List>{};
    final photos = <StyleImage>{};
    final scenes = Map<StyleScene, int>.identity();
    int scene(StyleScene s) => scenes.putIfAbsent(s, () => scenes.length);
    String photo(StyleImage image) {
      if (image.bytes case final bytes?) {
        pending[image.id] = bytes;
        photos.add(image);
      }
      return image.id;
    }

    String? blob(Uint8List? bytes) {
      if (bytes == null) return null;
      if (_assets[bytes] case final saved?) return saved;
      return pending.keys.firstWhere(
        (k) => identical(pending[k], bytes),
        orElse: () {
          final id = const Uuid().v4();
          pending[id] = bytes;
          return id;
        },
      );
    }

    scene(book.scene);
    _Json frame(StyleFrame f) => {
      'image': photo(f.image),
      'signal': f.signal.toJson(),
      'scene': scene(f.scene),
      'seed': f.seed,
      'prompt': f.prompt,
    };
    final data = {
      'version': 2,
      if (_pendingRemoval.isNotEmpty)
        'pendingRemoval': _pendingRemoval.toList(),
      'active': book.active.temporary ? null : book.active.id,
      'libraries': [
        for (final lib in book.libraries.where((l) => !l.temporary))
          {
            'id': lib.id,
            'name': lib.name,
            'seed': lib.seed,
            'mode': lib.mode.name,
            'favorites': lib.favoritesOnly,
            'clock': lib.clock,
            'rng': lib.cursor?.toString(),
            'blocks': [for (final b in lib.blocks) b.toJson()],
            'first': lib.firstId,
            'cover': lib.cover.name,
            'align': lib.coverY,
            'custom': lib.background == null ? null : photo(lib.background!),
            'archive': [
              for (final (i, signal) in lib.pastSignals.indexed)
                if (lib.retained[i] case final saved?)
                  frame(saved)
                else
                  {'signal': signal.toJson()},
            ],
            'history': [for (final f in lib.history) frame(f)],
          },
      ],
      'scenes': [
        for (final s in scenes.keys)
          {
            'params': s.params.toJson(),
            'source': blob(s.params.sourceImage),
            'sourceEnabled': s.sourceEnabled,
            'names': s.names,
            'hidden': s.hidden.toList(),
            'roles': [
              for (final c in s.params.characters)
                {
                  'prompt': c.prompt,
                  'negative': c.negativePrompt,
                  'grid': c.position,
                  'x': c.positionX,
                  'y': c.positionY,
                },
            ],
            'precise': [
              for (final r in s.params.preciseReferences)
                {
                  'image': blob(r.image),
                  'type': r.type.name,
                  'same': r.preferSameOutfit,
                  'enabled': r.enabled,
                  'strength': r.strength,
                  'fidelity': r.fidelity,
                },
            ],
            'vibes': [
              for (final v in s.params.vibeReferencesV4)
                {...v.toJson(), 'raw': blob(v.rawImageData)},
            ],
          },
      ],
    };
    final nextIds = _collectReferencedIds(data);
    var previousIds = const <String>{};
    var previousPending = const <String>{};
    if (await _manifest.exists()) {
      try {
        final previousRaw = jsonDecode(await _manifest.readAsString());
        if (previousRaw is Map) {
          final previousMap = Map<String, dynamic>.from(previousRaw);
          previousIds = _collectReferencedIds(
            previousMap,
            includeBlockPreviews: false,
          );
          final pendingList = previousMap['pendingRemoval'];
          if (pendingList is List) {
            previousPending = pendingList
                .whereType<String>()
                .where(_isManagedId)
                .toSet();
          }
        }
      } catch (_) {
        // 无法解析旧清单时不盲目排队删除任何文件，保护既有素材。
      }
    }
    // 仅追踪旧清单曾登记、且新清单已不再引用的受管 UUID 副本。
    final nextPending = <String>{
      ..._pendingRemoval,
      ...previousPending,
      ...previousIds.difference(nextIds).where(_isManagedId),
    }..removeAll(nextIds);
    if (nextPending.isNotEmpty) {
      data['pendingRemoval'] = nextPending.toList();
    } else {
      data.remove('pendingRemoval');
    }
    final encoded = utf8.encode(jsonEncode(data));
    await directory.create(recursive: true);
    for (final e in pending.entries) {
      await _write(_file(e.key), e.value);
      _assets[e.value] = e.key;
    }
    await _write(_manifest, encoded);
    _pendingRemoval
      ..clear()
      ..addAll(nextPending);
    for (final image in photos) {
      image.path = _file(image.id).path;
      image.bytes = null;
    }
  }
}
