import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/style_explore/style_book.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/services/style_book_store.dart';

StyleProposal propose(StyleLibrary lib) => StylePlanner.propose(
  lib.blocks,
  [for (final f in lib.history) f.signal],
  lib.mode,
  lib.randomState,
  librarySeed: lib.seed,
);

void main() {
  final bytes = Uint8List.fromList([1, 2, 3]);
  final signal = StyleSignal(
    [StylePick('a', true, 11), StylePick('clean', false, 10)],
    StyleMode.auto,
    StyleRoute.local,
  );
  final scene = StyleScene(
    ImageParams(
      model: ImageModels.animeDiffusionV5Full,
      nSamples: 5,
      prompt: 'subject',
      negativePrompt: 'rain',
      sourceImage: bytes,
      useCoords: true,
      characters: const [
        CharacterPrompt(prompt: 'coat', positionX: .23, positionY: .91),
        CharacterPrompt(prompt: 'hidden'),
      ],
      preciseReferences: [
        PreciseReference(type: PreciseRefType.outfit, image: bytes),
      ],
      vibeReferencesV4: [
        VibeReference(
          displayName: 'raw',
          vibeEncoding: '',
          rawImageData: bytes,
        ),
      ],
    ),
    {1},
    ['A', 'B'],
  );
  test(
    'first block across lanes, duplicate identity and independent copies',
    () {
      final book = StyleBook.empty('base');
      final lib = book.active;
      lib.add(StyleBlock('words', 'words', false, ['a']));
      lib.add(
        StyleBlock('artists', 'artists', true, [
          'a',
          'b',
        ], preview: 'preview.png'),
      );
      expect(lib.firstPreview, isNull);
      lib.remove(lib.blocks.first);
      expect(lib.firstPreview, isNull);
      lib.add(StyleBlock('more', 'more', true, ['Ａ', 'B', 'c']));
      expect(lib.size(true), 3);
      book.create('copy', copy: true);
      book.active.blocks.first.level = 4;
      expect(lib.blocks.first.level, 2);
      expect(book.active.firstPreview, 'preview.png');
      expect(book.active.history, isEmpty);
    },
  );

  test(
    'model projection preserves paused roles, coordinates, source and references',
    () {
      final request = scene.request(signal);
      expect(scene.recipe(signal), '1.1::artist:a::\nclean');
      expect(scene.request().prompt, 'subject');
      expect(request.nSamples, 1);
      expect(request.prompt, 'subject\n1.1::artist:a::\nclean');
      expect(request.characters.single.positionX, .23);
      expect(request.isImg2Img, isTrue);
      expect(request.preciseReferences, hasLength(1));
      expect(request.vibeReferencesV4, isEmpty);
      final previous = scene
          .withParams(
            scene.params.copyWith(model: ImageModels.animeDiffusionV45Full),
          )
          .request(signal);
      expect(previous.prompt, 'subject, 1.1::artist:a::, clean');
      expect(
        scene.withParams(previous).recipe(signal),
        '1.1::artist:a::, clean',
      );
      expect(previous.characters.single.position, 'B5');
      expect(previous.preciseReferences, isEmpty);
      expect(previous.vibeReferencesV4, hasLength(1));
      final turbo = scene
          .withParams(
            scene.params.copyWith(
              model: ImageModels.animeDiffusionV5FullMedium,
              preciseReferences: [],
            ),
          )
          .request(signal);
      expect(turbo.steps, 14);
      expect(turbo.negativePrompt, isEmpty);
      expect(scene.params.negativePrompt, 'rain');
      expect(scene.params.characters, hasLength(2));
    },
  );

  test(
    'atomic round trip restores scene, media, likes, mode and next proposal without temporary records',
    () async {
      final dir = await Directory.systemTemp.createTemp('style_book_test_');
      addTearDown(() => dir.delete(recursive: true));
      final store = StyleBookStore(dir);
      final book = (await store.load('primary'))..scene = scene;
      final lib = book.active
        ..mode = StyleMode.explore
        ..favoritesOnly = true;
      lib.add(
        StyleBlock('first', 'Artists', true, [
          for (var i = 0; i < 12; i++) 'Artist $i',
        ]),
      );
      for (var i = 0; i < 5; i++) {
        lib.present(
          propose(lib),
          scene,
          StyleImage.memory(Uint8List.fromList([i])),
          i,
          'image $i',
        );
      }
      lib.rate(lib.history[4], StyleVote.like);
      lib.rate(lib.history[1], StyleVote.like);
      lib.background = lib.history.first.image;
      lib.cover = StyleCover.custom;
      final expected = propose(lib);
      final first = store.save(book);
      book.create('unused', temporary: true, copy: true);
      book.active.present(
        propose(book.active),
        scene,
        StyleImage.memory(bytes),
        18,
        'temporary',
      );
      await Future.wait([first, store.save(book)]);
      final loaded = await StyleBookStore(dir).load('not used');
      expect(loaded.libraries, hasLength(1));
      final restored = loaded.active;
      expect(restored.history, hasLength(5));
      expect(restored.mode, StyleMode.explore);
      expect(restored.favoritesOnly, isTrue);
      expect(restored.liked.map((f) => f.seed), [1, 4]);
      expect(restored.current!.scene, same(loaded.scene));
      expect(loaded.scene.params.sourceImage, bytes);
      expect(loaded.scene.params.preciseReferences.single.image, bytes);
      expect(loaded.scene.params.vibeReferencesV4.single.rawImageData, bytes);
      expect(loaded.scene.hidden, {1});
      expect(loaded.scene.names, ['A', 'B']);
      expect(File(restored.background!.path!).readAsBytesSync(), [0]);
      expect(propose(restored).signal.toJson(), expected.signal.toJson());
      expect(propose(restored).randomState, expected.randomState);
      expect(
        dir.listSync().where((f) => f.path.endsWith('.bin')),
        hasLength(6),
      );
    },
  );

  test(
    'corrupt preferences never get replaced with an empty library',
    () async {
      final dir = await Directory.systemTemp.createTemp('style_broken_');
      addTearDown(() => dir.delete(recursive: true));
      final manifest = File('${dir.path}/book.json')..writeAsStringSync('{');
      await expectLater(
        StyleBookStore(dir).load('test'),
        throwsFormatException,
      );
      expect(manifest.readAsStringSync(), '{');
    },
  );
}
