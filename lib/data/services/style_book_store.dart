import 'dart:convert';
import 'dart:io';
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
  File get _manifest => File(p.join(directory.path, 'book.json'));
  File _file(String id) {
    if (!RegExp(r'^[a-f0-9-]{36}$').hasMatch(id)) {
      throw const FormatException('Invalid media ID');
    }
    return File(p.join(directory.path, '$id.bin'));
  }

  Future<StyleBook> load(String name) async {
    if (!await _manifest.exists()) return StyleBook.empty(name);
    final data = jsonDecode(await _manifest.readAsString()) as _Json;
    if (data['version'] != 1) {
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
      for (final f in (item['history'] as List).cast<_Json>()) {
        lib.history.add(
          StyleFrame(
            StyleSignal.fromJson(f['signal'] as _Json),
            scenes[f['scene'] as int],
            image(f['image'] as String),
            f['seed'] as int,
            f['prompt'] as String,
          ),
        );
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
  Future<void> save(StyleBook book) {
    final result = _tail.then((_) => _save(book));
    _tail = result.catchError((Object _) {});
    return result;
  }

  Future<void> _write(File target, List<int> bytes) async {
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(target.path);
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
    final data = {
      'version': 1,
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
            'history': [
              for (final f in lib.history)
                {
                  'image': photo(f.image),
                  'signal': f.signal.toJson(),
                  'scene': scene(f.scene),
                  'seed': f.seed,
                  'prompt': f.prompt,
                },
            ],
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
    final encoded = utf8.encode(jsonEncode(data));
    await directory.create(recursive: true);
    for (final e in pending.entries) {
      await _write(_file(e.key), e.value);
      _assets[e.value] = e.key;
    }
    await _write(_manifest, encoded);
    for (final image in photos) {
      image.path = _file(image.id).path;
      image.bytes = null;
    }
  }
}
