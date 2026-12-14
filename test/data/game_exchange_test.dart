import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/models/game_package.dart';
import 'package:nai_launcher/data/models/game_project.dart';
import 'package:nai_launcher/data/models/work_library.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';

import '../../tool/game_workshop/probe_recording.dart';

void main() {
  late Directory root, reader;
  late WorkLibraryService author, player;
  late GameProject game;
  late GameScene desk, door;
  late String photo;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('wof-exchange-');
    author = WorkLibraryService(Directory('${root.path}/author')..createSync());
    reader = Directory('${root.path}/reader')..createSync();
    player = WorkLibraryService(reader);
    game = GameProject.blank('夜班')
      ..notes = 'private-note'
      ..memory = 'private-memory'
      ..documents.add(
        GameDocument('draft', 'private.md', text: 'private-message'),
      )
      ..credit = '月影';
    desk = game.addScene('门卫室')..body = '雨敲打窗玻璃。';
    door = game.addScene('门外')..body = '雨停了。';
    photo = await author.storeArtwork(
      img.encodePng(
        img.Image(width: 12, height: 18)
          ..textData = {'Comment': 'private-image'}
          ..setPixelRgba(0, 0, 200, 50, 76, 255),
      ),
    );
    desk
      ..art = photo
      ..portrait = photo;
    desk.choices.add(SceneChoice(label: '开门', target: door.id, art: photo));
    game.jacket['cover'] = photo;
  });
  tearDown(() async {
    author.close();
    player.close();
    await root.delete(recursive: true);
  });
  Future<GamePackage> send(GameProject source, int version) async {
    final bundle = await author.packGame(source, version);
    return readGamePackage(bundle.bytes);
  }

  test(
    'A26 only one file reaches a clean installation, including a 15 MiB WAV',
    () async {
      final wav = recording();
      final voice = await author.storeAudio(wav, 'wav');
      desk.sounds[GameTrack.voice] = voice;
      desk.clipNames[voice] = 'private-voice.wav';
      desk.body = '不改台词 $photo';
      expect(author.saveDraft(game), isTrue);
      final published = author.publishGame(game);
      expect(author.releaseFor(game), (edition: 1, publish: false));
      final launch = author.startGame(published);
      author.advance(launch, launch.head, 0);

      final bundle = await author.packGame(
        author.publishedGame(published),
        published.edition,
      );
      final file = File('${root.path}/夜班.wofgame');
      await file.writeAsBytes(bundle.bytes);
      final data = await file.readAsBytes();
      final zip = ZipDecoder().decodeBytes(data);
      expect(zip.length, 3);
      expect(
        utf8.decode(zip.findFile('game.json')!.content),
        isNot(contains('private')),
      );
      final preview = await readGamePackage(data);
      expect(preview.game.scenes.first.body, '不改台词 $photo');
      expect(preview.game.scenes.first.clipNames, isEmpty);
      expect(preview.images.length, 1);
      expect(preview.game.artworkIds.toSet(), {preview.images.keys.single});
      expect(preview.images.keys.single, isNot(photo));
      expect(img.decodePng(preview.cover!)!.textData?['Comment'], isNull);
      expect(preview.audio[voice]!.length, wav.length);
      expect(player.list(WorkKind.adventure), isEmpty);
      expect(player.inspectPackage(preview), GameImport.fresh);
      expect(author.inspectPackage(preview), GameImport.author);
      final work = await player.installGame(preview);
      expect(work.imprint.author, '月影');
      expect(work.importedGame, isTrue);
      expect(player.drafts(), isEmpty);
      expect(player.plays(work.id), isEmpty);
      expect(
        player.artwork(preview.images.keys.single).readAsBytesSync(),
        preview.cover,
      );
      final received = await player.audioFile(voice).readAsBytes();
      expect(received.last, 42);
      expect(sha256.convert(received), sha256.convert(wav));
      final first = player.startGame(work);
      player.advance(first, first.head, 0);
      player.close();
      player = WorkLibraryService(reader);
      final saved = player.resumeGame(first.id);
      expect(saved.at(saved.head).body, '雨停了。');
      expect(saved.project.notes, isEmpty);
      expect(saved.project.documents, isEmpty);
    },
  );

  test(
    'A07 moving a pinned entry to another book preserves a single local identity',
    () {
      final first = TextLorebookGroup(
        id: 'a',
        name: '航路',
        createdAt: DateTime(2026),
      );
      final second = TextLorebookGroup(
        id: 'b',
        name: '旅人',
        createdAt: DateTime(2026),
      );
      const role = TextLorebookEntry(
        id: 'actor',
        name: '引航员',
        keys: ['灯'],
        content: '看守白灯塔',
        groupId: 'a',
      );
      final world = GameWorld()
        ..mount(first, [role])
        ..player = role.id
        ..toggle(role);
      world.profiles[role.id] = 'original';
      final moved = role.copyWith(groupId: 'b', content: '换班后乘船离开');
      world.mount(second, [moved]);
      world.unmount(first.id);
      final restored = GameWorld.decode(
        jsonDecode(jsonEncode(world.encode(draft: true))),
      );
      expect(restored.entries.single.content, moved.content);
      expect(restored.differences(second.id, [moved]), isEmpty);
      expect(restored.player, role.id);
      expect(restored.profiles[role.id], 'original');
      expect(restored.resolved.single.enabled, isFalse);
      restored.mount(second, []);
      expect(restored.player, isNull);
      expect(restored.profiles, isEmpty);
    },
  );

  test(
    'A07 A26 world-only edition remaps artwork and leaves the private profile at the sender',
    () async {
      final project = GameProject.blank('南山')
        ..world = GameWorld(
          entries: [
            TextLorebookEntry(
              id: 'role',
              name: '阿黎',
              category: '角色',
              keys: const ['黎'],
              content: '守林人',
              groupId: 'original',
              illustration: photo,
            ),
            const TextLorebookEntry(
              id: 'gate',
              name: '山门',
              keys: ['门'],
              content: '一扇木门',
            ),
          ],
          books: const {'original': 'private-source'},
          profiles: const {'role': 'private-persona'},
          player: 'role',
          excluded: const {'gate'},
          depth: 3,
          budget: 680,
          recursive: false,
        );
      expect(author.saveDraft(project), isTrue);
      final published = author.publishGame(project);
      final preview = await send(
        author.publishedGame(published),
        published.edition,
      );
      expect(preview.game.requiresHost, isTrue);
      expect(preview.game.worldOnly, isTrue);
      final work = await player.installGame(preview);
      final world = player.publishedGame(work).world!;
      expect(world.entries.first.illustration, preview.images.keys.single);
      expect(world.entries.first.illustration, isNot(photo));
      expect(world.entries.first.groupId, isNull);
      expect(world.entries.last.enabled, isFalse);
      expect(world.books, isEmpty);
      expect(world.profiles, isEmpty);
      expect(world.player, 'role');
      expect(world.depth, 3);
      expect(world.budget, 680);
      expect(world.recursive, isFalse);
      expect(
        author.draft(project.id).world!.profiles['role'],
        'private-persona',
      );
      expect(
        player.artwork(world.entries.first.illustration!).existsSync(),
        isTrue,
      );
    },
  );

  test('A27 repeats, conflict, same title, old save and new edition', () async {
    final v1 = await send(game, 1);
    final first = await player.installGame(v1);
    final old = player.startGame(first);
    expect(player.inspectPackage(v1), GameImport.installed);
    expect((await player.installGame(v1)).id, first.id);
    game.title = '雨夜';
    final conflict = await send(game, 1);
    expect(player.inspectPackage(conflict), GameImport.conflict);
    await expectLater(
      player.installGame(conflict),
      throwsA(PackageIssue.changed),
    );
    final other = GameProject.blank(first.title)..addScene('窗外');
    other.scenes.first.body = '风声。';
    await player.installGame(await send(other, 1));
    expect(player.list(WorkKind.adventure), hasLength(2));
    desk.art = await author.storeArtwork(
      img.encodePng(img.Image(width: 10, height: 8)),
    );
    desk.choices.single.label = '留在门内';
    final v2 = await send(game, 2);
    expect(player.inspectPackage(v2), GameImport.upgrade);
    final second = await player.installGame(v2);
    expect(second.id, first.id);
    expect(second.title, '雨夜');
    expect(player.inspectPackage(v1), GameImport.older);
    await expectLater(player.installGame(v1), throwsA(PackageIssue.changed));
    final saved = player.resumeGame(old.id);
    final current = player.startGame(second);
    expect(saved.project.scenes.first.art, v1.images.keys.single);
    expect(
      current.project.scenes.first.art,
      isNot(saved.project.scenes.first.art),
    );
    expect(current.options(current.head).single.label, '留在门内');
    expect(saved.options(saved.head).single.label, '开门');
    expect(player.advance(saved, saved.head, 0).edition, 1);
    expect(current.edition, 2);
  });
  test(
    'A27 an invalid or incomplete local package never mutates the library',
    () async {
      final upload = await author.packGame(game, 1);
      final missing = Archive()
        ..addFile(
          ZipDecoder().decodeBytes(upload.bytes).findFile('game.json')!,
        );
      await expectLater(
        readGamePackage(Uint8List.fromList(ZipEncoder().encode(missing)!)),
        throwsA(PackageIssue.invalid),
      );
      await expectLater(
        readGamePackage(Uint8List(18)),
        throwsA(PackageIssue.invalid),
      );
      await author.artwork(photo).delete();
      await expectLater(
        author.packGame(game, 1),
        throwsA(PackageIssue.incomplete),
      );
      expect(player.list(WorkKind.adventure), isEmpty);
    },
  );
  test(
    'A26 transfer custom player without editors, update nested image references',
    () async {
      final project = GameProgram.fromSource(
        File('test/data/fixtures/cloud.wof.json').readAsStringSync(),
      );
      final program = project.program!;
      program.settings['goods'] = [
        {'image': 'art:$photo'},
      ];
      program.initial['icon'] = 'art:$photo';
      final preview = await send(project, 1);
      expect(preview.game.program!.editors, isEmpty);
      expect(preview.game.program!.player, program.player);
      expect(
        preview.game.artworkIds.toList(),
        List.filled(2, preview.images.keys.single),
      );
      expect(preview.images.keys.single, isNot(photo));
      expect(player.list(WorkKind.adventure), isEmpty);
    },
  );
  test(
    'A27 optional host has a real offline path, required host has none',
    () async {
      game.direction = const GameDirection(style: GameFreedom.guided);
      final optional = await send(game, 1);
      expect(optional.game.requiresHost, isFalse);
      final work = await player.installGame(optional);
      expect(player.startGame(work).project.requiresHost, isFalse);
      game.direction = const GameDirection(
        style: GameFreedom.free,
        requireModel: true,
      );
      final required = await send(game, 2);
      expect(required.game.requiresHost, isTrue);
      final second = await player.installGame(required);
      expect(() => player.startGame(second), throwsStateError);
      expect(player.plays(work.id), hasLength(1));
    },
  );
}
