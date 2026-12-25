import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/style_explore/style_book.dart';
import 'package:nai_launcher/data/services/style_book_store.dart';

StyleProposal _next(StyleLibrary lib) => StylePlanner.propose(
  lib.blocks,
  lib.learningHistory,
  lib.mode,
  lib.randomState,
  librarySeed: lib.seed,
);

StyleFrame _add(
  StyleLibrary library,
  int seed, {
  StyleImage? image,
  StyleScene? scene,
}) {
  library.present(
    _next(library),
    scene ?? StyleScene(ImageParams(prompt: 'scene-$seed')),
    image ?? StyleImage.memory(Uint8List.fromList([seed])),
    seed,
    'prompt-$seed',
  );
  return library.current!;
}

void main() {
  late Directory dir;
  late File manifest;
  late StyleBook book;
  late StyleLibrary first;
  late StyleBookStore initial;
  Map<String, dynamic> data() =>
      jsonDecode(manifest.readAsStringSync()) as Map<String, dynamic>;
  void write(Map<String, dynamic> data) =>
      manifest.writeAsStringSync(jsonEncode(data));
  File image(StyleFrame f) => File('${dir.path}/${f.image.id}.bin');
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('style_session_');
    manifest = File('${dir.path}/book.json');
    initial = StyleBookStore(dir);
    first = StyleLibrary('a', seed: 32700001)..favoritesOnly = true;
    first.add(
      StyleBlock('ink', 'Ink', true, [for (var i = 0; i < 18; i++) 'artist$i']),
    );
    first.add(
      StyleBlock('light', 'Light', false, [
        for (var i = 0; i < 12; i++) 'light$i',
      ]),
    );
    book = StyleBook(
      [first],
      first,
      scene: const StyleScene(ImageParams(prompt: 'current scene')),
    );
  });
  tearDown(() => dir.delete(recursive: true));

  test(
    'v1 launch keeps complete feedback replay and liked recipes while the stage starts empty',
    () async {
      for (var i = 0; i < 25; i++) {
        final f = _add(first, i);
        if (i % 5 == 0) first.rate(f, StyleVote.down);
        if (i % 3 == 0) first.rate(f, StyleVote.like);
      }
      first.rate(
        first.history[4],
        StyleVote.like,
      ); // Late feedback also resets cursor.
      final order = first.liked.map((f) => f.seed).toList();
      final signals = first.learningHistory.map((s) => s.toJson()).toList();
      final expected = _next(first);
      await initial.save(book);
      final old = data()..['version'] = 1;
      ((old['libraries'] as List).single as Map).remove('archive');
      write(old);
      final store = StyleBookStore(dir);
      await Future.wait([store.beginSession(), store.beginSession()]);
      final after = await store.load('fallback');
      final lib = after.active;
      expect(lib.history, isEmpty);
      expect(lib.current, isNull);
      expect(lib.favoritesOnly, isFalse);
      expect(lib.clock, first.clock);
      expect(lib.liked.map((f) => f.seed), order);
      expect(lib.learningHistory.map((s) => s.toJson()), signals);
      expect(lib.randomState, first.randomState);
      expect(_next(lib).signal.toJson(), expected.signal.toJson());
      expect(_next(lib).randomState, expected.randomState);
      expect(after.scene.params.prompt, 'current scene');
      for (final f in first.history) {
        expect(image(f).existsSync(), f.liked);
        if (f.liked) {
          final retained = lib.liked.singleWhere((r) => r.seed == f.seed);
          expect(retained.prompt, f.prompt);
          expect(retained.scene.params.prompt, f.scene.params.prompt);
          expect(image(f).readAsBytesSync(), [f.seed]);
        } else {
          expect(
            manifest.readAsStringSync(),
            isNot(contains('"prompt-${f.seed}"')),
          );
        }
      }
      final snapshot = manifest.readAsStringSync();
      await StyleBookStore(dir).beginSession();
      expect(manifest.readAsStringSync(), snapshot);
    },
  );

  test(
    'same-process reload, unlike, undo, next launch and repeated cleanup',
    () async {
      final f = _add(first, 1);
      first.rate(f, StyleVote.like);
      await initial.save(book);
      final store = StyleBookStore(dir);
      await store.beginSession();
      final after = await store.load('a');
      final lib = after.active;
      final saved = lib.liked.single;
      lib.rate(saved, StyleVote.like);
      await store.save(after);
      expect(image(f).existsSync(), true);
      expect(lib.learningHistory.single.vote, StyleVote.pass);
      lib.rate(saved, StyleVote.like);
      final newFrame = _add(lib, 2);
      await store.save(after);
      await store.beginSession();
      final same = (await store.load('a')).active;
      expect(same.history.single.seed, 2);
      expect(same.liked.single.seed, 1);
      expect(image(newFrame).existsSync(), true);
      lib.rate(saved, StyleVote.like);
      lib.rate(newFrame, StyleVote.like);
      await store.save(after);
      final restart = StyleBookStore(dir);
      await restart.beginSession();
      final restored = (await restart.load('a')).active;
      expect(restored.history, isEmpty);
      expect(restored.liked.single.seed, 2);
      expect(restored.learningHistory.map((s) => s.vote), [
        StyleVote.pass,
        StyleVote.like,
      ]);
      expect(image(f).existsSync(), false);
      expect(image(newFrame).existsSync(), true);
    },
  );

  test(
    'only retired IDs are eligible across libraries, covers, references and unrelated files',
    () async {
      final shared = _add(first, 1);
      final cover = _add(first, 2);
      final reference = _add(first, 3);
      final actual = _add(first, 4);
      final orphan = File(
        '${dir.path}/ab000001-1234-4567-8123-1234567890ab.bin',
      )..writeAsBytesSync([42]);
      final exported = File('${dir.path}/export.png')..writeAsBytesSync([4]);
      book.create('other', copy: true);
      final other = book.active..background = cover.image;
      final liked = _add(other, 5, image: shared.image);
      other.rate(liked, StyleVote.like);
      final pass = _add(other, 6);
      await initial.save(book);
      final json = data();
      ((json['scenes'] as List).first as Map)['source'] = reference.image.id;
      write(json);
      final store = StyleBookStore(dir);
      await store.beginSession();
      final after = await store.load('a');
      expect(after.active.name, 'other');
      expect(after.libraries.every((l) => l.history.isEmpty), isTrue);
      expect(after.libraries.first.learningHistory, hasLength(4));
      expect(after.active.liked.single.image.id, shared.image.id);
      expect(after.active.background!.id, cover.image.id);
      expect(after.scene.params.sourceImage, [3]);
      for (final f in [shared, cover, reference]) {
        expect(image(f).existsSync(), isTrue);
      }
      expect(image(actual).existsSync(), isFalse);
      expect(image(pass).existsSync(), isFalse);
      expect(orphan.readAsBytesSync(), [42]);
      expect(exported.readAsBytesSync(), [4]);
    },
  );

  test(
    'failed manifest commit never deletes a picture and retry is safe',
    () async {
      final f = _add(first, 7);
      await initial.save(book);
      final before = manifest.readAsStringSync();
      final blocked = Directory('${manifest.path}.tmp')..createSync();
      final store = StyleBookStore(dir);
      await expectLater(
        store.beginSession(),
        throwsA(isA<FileSystemException>()),
      );
      expect(manifest.readAsStringSync(), before);
      expect(image(f).existsSync(), true);
      blocked.deleteSync();
      await store.beginSession();
      expect(image(f).existsSync(), false);
      expect((await store.load('a')).active.learningHistory, hasLength(1));
    },
  );

  test(
    'malformed records and unknown versions leave manifest and media intact',
    () async {
      final f = _add(first, 7);
      await initial.save(book);
      final original = manifest.readAsStringSync();
      for (final broken in [
        '{',
        original.replaceFirst('"version":2', '"version":77'),
        original.replaceFirst(f.image.id, '../outside'),
        original.replaceFirst('"vote":"pass"', '"vote":"bad"'),
      ]) {
        expect(broken, isNot(original));
        manifest.writeAsStringSync(broken);
        await expectLater(
          StyleBookStore(dir).beginSession(),
          throwsA(anything),
        );
        expect(image(f).existsSync(), isTrue);
        expect(manifest.readAsStringSync(), broken);
      }
    },
  );

  test(
    'deletion journal survives blocked paths and is rechecked after another save',
    () async {
      final f = _add(first, 9);
      await initial.save(book);
      final file = image(f);
      file.deleteSync();
      final blocked = Directory(file.path)..createSync();
      final store = StyleBookStore(dir);
      await store.beginSession();
      expect(blocked.existsSync(), true);
      expect(data()['pendingRemoval'], [f.image.id]);
      final after = await store.load('a');
      await store.save(after);
      expect(data()['pendingRemoval'], [f.image.id]);
      blocked.deleteSync();
      file.writeAsBytesSync([9]);
      await StyleBookStore(dir).beginSession();
      expect(file.existsSync(), false);
      expect(data()['pendingRemoval'], isEmpty);
    },
  );
}
