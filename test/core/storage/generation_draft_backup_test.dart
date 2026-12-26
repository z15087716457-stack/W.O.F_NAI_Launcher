import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/storage/generation_draft_backup.dart';
import 'package:path/path.dart' as p;

void main() {
  test(
    'two settings edits share media and both versions expand to standalone JSON',
    () {
      final dir = Directory.systemTemp.createTempSync('generation-backup-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final image = Uint8List.fromList(
        List<int>.generate(8192, (i) => i % 251),
      );
      Map<String, dynamic> draft(int steps, Object source, Object empty) => {
        'fields': {'prompt': 'sourceImage'},
        'generation': {'steps': steps},
        'sourceImage': source,
        'maskImage': null,
        'precise': [
          {'image': source},
        ],
        'vibes': [
          {
            'rawImageData': source,
            'thumbnail': empty,
            'vibeEncoding': 'encoding fixture',
          },
        ],
        'workflow': {'temporaryEnhanceSource': source},
      };
      final a = GenerationDraftBackup.write(
        dir,
        draft(28, image, Uint8List(0)),
      );
      final b = GenerationDraftBackup.write(
        dir,
        draft(29, image, Uint8List(0)),
      );
      final original = draft(28, base64Encode(image), '');
      final legacy = File(p.join(dir.path, 'legacy.json'))
        ..writeAsStringSync(jsonEncode(original));
      expect(Directory(p.join(dir.path, 'media')).listSync().length, 3);
      expect(b.lengthSync(), lessThan(image.length));
      expect(GenerationDraftBackup.read(legacy), original);
      expect(GenerationDraftBackup.read(a), original);
      expect(GenerationDraftBackup.read(b), draft(29, base64Encode(image), ''));
      final blob = Directory(p.join(dir.path, 'media'))
          .listSync()
          .whereType<File>()
          .singleWhere((file) => file.lengthSync() == image.length);
      blob.writeAsBytesSync([0]);
      expect(() => GenerationDraftBackup.read(a), throwsFormatException);
    },
  );

  test(
    'prune enforces maxSnapshots & maxAge and garbage-collects unreferenced media blobs',
    () {
      final dir = Directory.systemTemp.createTempSync('generation-prune-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final base = DateTime(2026, 12, 9, 12);
      final sharedImg = Uint8List.fromList(
        List<int>.generate(4096, (i) => i % 199),
      );
      final oldOnlyImg = Uint8List.fromList(
        List<int>.generate(4096, (i) => (i + 7) % 197),
      );
      final newestOnlyImg = Uint8List.fromList(
        List<int>.generate(4096, (i) => (i + 13) % 193),
      );

      Map<String, dynamic> makeDraft(Uint8List img, Uint8List shared) => {
        'sourceImage': img,
        'maskImage': shared,
        'precise': const <Map<String, dynamic>>[],
        'vibes': const <Map<String, dynamic>>[],
        'workflow': {'temporaryEnhanceSource': null},
      };

      // Write an expired snapshot (10 days old) with oldOnlyImg.
      final expired = GenerationDraftBackup.write(
        dir,
        makeDraft(oldOnlyImg, sharedImg),
        maxSnapshots: null,
        maxAge: null,
        now: base.subtract(const Duration(days: 10)),
      );
      expired.setLastModifiedSync(base.subtract(const Duration(days: 10)));

      // Write 3 recent snapshots with maxSnapshots=2 -> oldest recent + expired removed.
      final kept1 = GenerationDraftBackup.write(
        dir,
        makeDraft(oldOnlyImg, sharedImg),
        maxSnapshots: null,
        maxAge: null,
        now: base.subtract(const Duration(minutes: 3)),
      );
      kept1.setLastModifiedSync(base.subtract(const Duration(minutes: 3)));

      final kept2 = GenerationDraftBackup.write(
        dir,
        makeDraft(newestOnlyImg, sharedImg),
        maxSnapshots: null,
        maxAge: null,
        now: base.subtract(const Duration(minutes: 2)),
      );
      kept2.setLastModifiedSync(base.subtract(const Duration(minutes: 2)));

      final newest = GenerationDraftBackup.write(
        dir,
        makeDraft(newestOnlyImg, sharedImg),
        maxSnapshots: 2,
        maxAge: const Duration(days: 7),
        now: base,
      );

      final manifests = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList();
      expect(manifests.length, 2);
      expect(expired.existsSync(), isFalse);
      expect(kept1.existsSync(), isFalse);
      expect(kept2.existsSync(), isTrue);
      expect(newest.existsSync(), isTrue);

      // oldOnlyImg is no longer referenced and must have been GC'd; sharedImg + newestOnlyImg stay.
      final mediaFiles = Directory(
        p.join(dir.path, 'media'),
      ).listSync().whereType<File>().toList();
      expect(mediaFiles.length, 2);
      expect(
        GenerationDraftBackup.read(newest)['sourceImage'],
        base64Encode(newestOnlyImg),
      );
      expect(
        GenerationDraftBackup.read(kept2)['maskImage'],
        base64Encode(sharedImg),
      );
    },
  );

  test(
    'writeJsonText deduplicates base64 viewer snapshots and preserves non-media snapshots with bounded retention',
    () {
      final dir = Directory.systemTemp.createTempSync('generation-jsontext-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final imgBytes = Uint8List.fromList(
        List<int>.generate(6000, (i) => i % 241),
      );
      final imgB64 = base64Encode(imgBytes);
      final viewerPayload = {
        'fields': {'prompt': '1girl'},
        'sourceImage': imgB64,
        'maskImage': null,
        'vibes': [
          {'id': 'v1', 'rawImageData': imgB64, 'thumbnail': imgB64},
        ],
      };

      final f1 = GenerationDraftBackup.writeJsonText(
        dir,
        prefix: 'before-viewer',
        snapshot: jsonEncode(viewerPayload),
      );
      expect(f1.lengthSync(), lessThan(imgB64.length));
      expect(GenerationDraftBackup.read(f1), viewerPayload);

      final plain = GenerationDraftBackup.writeJsonText(
        dir,
        prefix: 'before-blocks',
        snapshot: jsonEncode({'kind': 'pending-block-edit', 'id': 'blk_1'}),
      );
      expect(jsonDecode(plain.readAsStringSync()), {
        'kind': 'pending-block-edit',
        'id': 'blk_1',
      });
    },
  );

  test('prune and clear leave unrelated non-backup files untouched', () {
    final dir = Directory.systemTemp.createTempSync('generation-unrelated-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final media = Directory(p.join(dir.path, 'media'))..createSync();
    final note = File(p.join(dir.path, 'notes.txt'))..writeAsStringSync('note');
    final other = File(p.join(media.path, 'other.png'))
      ..writeAsStringSync('keep');
    GenerationDraftBackup.write(dir, {
      'sourceImage': Uint8List.fromList([1, 2, 3]),
    });
    GenerationDraftBackup.prune(dir);
    expect(other.readAsStringSync(), 'keep');
    GenerationDraftBackup.clear(dir);
    expect(note.readAsStringSync(), 'note');
    expect(other.readAsStringSync(), 'keep');
  });

  test('clear removes all snapshots and media blobs safely', () {
    final dir = Directory.systemTemp.createTempSync('generation-clear-');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final img = Uint8List.fromList(List<int>.generate(2048, (i) => i % 251));
    GenerationDraftBackup.write(dir, {
      'sourceImage': img,
      'maskImage': null,
      'precise': const <Map<String, dynamic>>[],
      'vibes': const <Map<String, dynamic>>[],
      'workflow': {'temporaryEnhanceSource': null},
    });
    expect(Directory(p.join(dir.path, 'media')).existsSync(), isTrue);

    final result = GenerationDraftBackup.clear(dir);
    expect(result.deletedSnapshots, 1);
    expect(result.deletedMedia, 1);
    expect(result.freedBytes, greaterThanOrEqualTo(img.length));
    expect(dir.listSync(), isEmpty);

    // Clearing a non-existent directory is a safe no-op.
    final missing = Directory(p.join(dir.path, 'missing'));
    final emptyResult = GenerationDraftBackup.clear(missing);
    expect(emptyResult.totalDeleted, 0);
  });

  test(
    'concurrent media and text backups across prefixes stay expandable with exact bytes',
    () async {
      final largeMask = Uint8List(4 * 1024 * 1024);
      for (var i = 0; i < largeMask.length; i += 4096) {
        largeMask[i] = (i ~/ 4096) % 251;
      }

      for (var round = 0; round < 4; round++) {
        final dir = Directory.systemTemp.createTempSync(
          'generation-concurrent-$round-',
        );
        addTearDown(() {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        });

        final sourceBytes = Uint8List.fromList([4, 6, 7, round, 99, 128]);
        final viewerExtra = Uint8List.fromList(
          List<int>.generate(16384, (i) => (i + round * 17) % 247),
        );
        final viewerPayload = <String, dynamic>{
          'fields': {'prompt': 'viewer-$round'},
          'sourceImage': base64Encode(sourceBytes),
          'maskImage': base64Encode(viewerExtra),
        };

        final mediaDraft = <String, dynamic>{
          'fields': {'prompt': 'gen-$round'},
          'sourceImage': sourceBytes,
          'maskImage': largeMask,
        };
        final mediaWrite = writeDraftBackupInBackground(
          dir.path,
          mediaDraft,
          prefix: 'before-generation',
        );
        final textWrite = writeDraftBackupTextInBackground(
          dir.path,
          prefix: 'before-agent',
          snapshot: jsonEncode({
            'fields': {'prompt': 'offline-$round'},
          }),
        );
        final viewerWrite = writeDraftBackupTextInBackground(
          dir.path,
          prefix: 'before-viewer',
          snapshot: jsonEncode(viewerPayload),
        );

        final paths = await Future.wait<String>([
          mediaWrite,
          textWrite,
          viewerWrite,
        ]);

        final expandedMedia = GenerationDraftBackup.read(File(paths[0]));
        expect(expandedMedia['fields']['prompt'], 'gen-$round');
        expect(
          base64Decode(expandedMedia['sourceImage'] as String),
          equals(sourceBytes),
        );
        expect(
          base64Decode(expandedMedia['maskImage'] as String),
          equals(largeMask),
        );

        final expandedText = GenerationDraftBackup.read(File(paths[1]));
        expect(expandedText['fields']['prompt'], 'offline-$round');

        final expandedViewer = GenerationDraftBackup.read(File(paths[2]));
        expect(expandedViewer['fields']['prompt'], 'viewer-$round');
        expect(
          base64Decode(expandedViewer['sourceImage'] as String),
          equals(sourceBytes),
        );
        expect(
          base64Decode(expandedViewer['maskImage'] as String),
          equals(viewerExtra),
        );

        expect(_listTmpFiles(dir), isEmpty);
      }
    },
  );

  test(
    'concurrent same-image reuse, different prefixes, and prune preserve every retained snapshot',
    () async {
      final dir = Directory.systemTemp.createTempSync(
        'generation-reuse-prune-',
      );
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final sharedSource = Uint8List.fromList(
        List<int>.generate(65536, (i) => (i * 3 + 5) % 251),
      );
      final masks = <String, Uint8List>{
        for (var i = 0; i < 6; i++)
          'mask-$i': Uint8List.fromList(
            List<int>.generate(32768, (j) => (j + i * 31) % 241),
          ),
      };

      final dirPath = dir.path;
      final futures = <Future<void>>[
        for (var i = 0; i < 6; i++)
          writeDraftBackupInBackground(dirPath, <String, dynamic>{
            'tag': 'mask-$i',
            'sourceImage': sharedSource,
            'maskImage': masks['mask-$i']!,
          }, prefix: i.isEven ? 'before-generation' : 'before-viewer').then(
            (_) {},
          ),
        writeDraftBackupTextInBackground(
          dirPath,
          prefix: 'before-agent',
          snapshot: jsonEncode({'tag': 'text-agent'}),
        ).then((_) {}),
        Isolate.run(() {
          GenerationDraftBackup.prune(Directory(dirPath), maxSnapshots: 4);
        }),
      ];

      await Future.wait(futures);

      final manifests = dir
          .listSync(followLinks: false)
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList();
      expect(manifests, isNotEmpty);

      for (final manifest in manifests) {
        final expanded = GenerationDraftBackup.read(manifest);
        final tag = expanded['tag'] as String;
        if (tag.startsWith('mask-')) {
          expect(
            base64Decode(expanded['sourceImage'] as String),
            equals(sharedSource),
          );
          expect(
            base64Decode(expanded['maskImage'] as String),
            equals(masks[tag]!),
          );
        } else {
          expect(tag, 'text-agent');
        }
      }

      expect(_listTmpFiles(dir), isEmpty);
    },
  );

  test(
    'concurrent writes and manual clear never leave torn snapshots or orphan temp files',
    () async {
      final largePayload = Uint8List(512 * 1024);
      for (var i = 0; i < largePayload.length; i += 1024) {
        largePayload[i] = (i ~/ 1024) % 239;
      }

      for (var round = 0; round < 4; round++) {
        final dir = Directory.systemTemp.createTempSync(
          'generation-clear-race-$round-',
        );
        addTearDown(() {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        });

        final seedBytes = Uint8List.fromList([10, 20, round, 40]);
        GenerationDraftBackup.write(dir, {
          'kind': 'seed',
          'sourceImage': seedBytes,
        });

        final freshBytes = Uint8List.fromList([50, 60, round, 80]);
        final freshDraft = <String, dynamic>{
          'kind': 'fresh',
          'sourceImage': freshBytes,
          'maskImage': largePayload,
        };
        final tasks = <Future<Object?>>[
          writeDraftBackupInBackground(
            dir.path,
            freshDraft,
            prefix: 'before-generation',
          ),
          clearDraftBackupsInBackground(dir.path),
          writeDraftBackupTextInBackground(
            dir.path,
            prefix: 'before-agent',
            snapshot: jsonEncode({'kind': 'text'}),
          ),
        ];
        await Future.wait(tasks);

        final survivingManifests = dir.existsSync()
            ? dir
                  .listSync(followLinks: false)
                  .whereType<File>()
                  .where((f) => f.path.endsWith('.json'))
                  .toList()
            : <File>[];

        for (final manifest in survivingManifests) {
          final expanded = GenerationDraftBackup.read(manifest);
          final kind = expanded['kind'] as String;
          if (kind == 'fresh') {
            expect(
              base64Decode(expanded['sourceImage'] as String),
              equals(freshBytes),
            );
            expect(
              base64Decode(expanded['maskImage'] as String),
              equals(largePayload),
            );
          } else if (kind == 'seed') {
            expect(
              base64Decode(expanded['sourceImage'] as String),
              equals(seedBytes),
            );
          } else {
            expect(kind, 'text');
          }
        }

        expect(_listTmpFiles(dir), isEmpty);
      }
    },
  );

  test(
    'independent isolates using equivalent path spellings serialize via OS lock without corrupting shared media',
    () async {
      final dir = Directory.systemTemp.createTempSync('generation-instances-');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final sub = Directory(p.join(dir.path, 'nested'))..createSync();
      final equivalentPaths = <String>[
        dir.path,
        p.join(sub.path, '..'),
        if (Platform.isWindows)
          dir.path.replaceAll(r'\', '/')
        else
          '${dir.path}/.',
      ];

      final shared = Uint8List.fromList(
        List<int>.generate(49152, (i) => (i * 7 + 11) % 251),
      );
      final uniquePayloads = <Uint8List>[
        for (var i = 0; i < 4; i++)
          Uint8List.fromList(
            List<int>.generate(24576, (j) => (j + i * 29) % 233),
          ),
      ];

      // Bypass the main-isolate async queue by invoking synchronous APIs
      // directly from independent Isolates to exercise the OS lock layer.
      final results = await Future.wait<String>([
        for (var i = 0; i < uniquePayloads.length; i++)
          Isolate.run(() {
            final path = equivalentPaths[i % equivalentPaths.length];
            final payload = uniquePayloads[i];
            final workerDraft = <String, dynamic>{
              'worker': i,
              'sourceImage': shared,
              'maskImage': payload,
            };
            return GenerationDraftBackup.write(
              Directory(path),
              workerDraft,
              prefix: i.isEven ? 'before-generation' : 'before-viewer',
            ).path;
          }),
        Isolate.run(() {
          final path = equivalentPaths.last;
          return GenerationDraftBackup.writeJsonText(
            Directory(path),
            prefix: 'before-agent',
            snapshot: jsonEncode({'worker': -1, 'kind': 'agent-text'}),
          ).path;
        }),
      ]);

      for (var i = 0; i < uniquePayloads.length; i++) {
        final expanded = GenerationDraftBackup.read(File(results[i]));
        expect(expanded['worker'], i);
        expect(base64Decode(expanded['sourceImage'] as String), equals(shared));
        expect(
          base64Decode(expanded['maskImage'] as String),
          equals(uniquePayloads[i]),
        );
      }
      final agentExpanded = GenerationDraftBackup.read(File(results.last));
      expect(agentExpanded['kind'], 'agent-text');
      expect(_listTmpFiles(dir), isEmpty);
    },
  );

  test(
    'concurrent readers never observe torn manifests during writes and prunes',
    () async {
      final dir = Directory.systemTemp.createTempSync('generation-read-race-');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final payload = Uint8List.fromList(
        List<int>.generate(32768, (i) => (i * 5 + 3) % 251),
      );
      final initialPaths = <String>[
        for (var i = 0; i < 3; i++)
          GenerationDraftBackup.write(dir, <String, dynamic>{
            'seq': i,
            'sourceImage': payload,
            'maskImage': Uint8List.fromList(
              List<int>.generate(16384, (j) => (j + i) % 241),
            ),
          }, maxSnapshots: 10).path,
      ];

      final dirPath = dir.path;
      final expectedSourceB64 = base64Encode(payload);

      final writer = Isolate.run(() {
        for (var i = 3; i < 12; i++) {
          final nextDraft = <String, dynamic>{
            'seq': i,
            'sourceImage': payload,
            'maskImage': Uint8List.fromList(
              List<int>.generate(16384, (j) => (j + i) % 241),
            ),
          };
          GenerationDraftBackup.write(
            Directory(dirPath),
            nextDraft,
            maxSnapshots: 2,
          );
        }
      });

      final reader = Isolate.run(() {
        var readsAttempted = 0;
        for (var loop = 0; loop < 15; loop++) {
          final currentFiles = <String>{
            ...initialPaths,
            ...Directory(dirPath)
                .listSync(followLinks: false)
                .whereType<File>()
                .where((f) => f.path.endsWith('.json'))
                .map((f) => f.path),
          };
          for (final filePath in currentFiles) {
            readsAttempted++;
            try {
              final expanded = GenerationDraftBackup.read(File(filePath));
              if (expanded['sourceImage'] != expectedSourceB64) {
                throw StateError('Mismatched sourceImage bytes for $filePath');
              }
            } on PathNotFoundException catch (error) {
              // Only the manifest itself may be absent if pruned before the
              // reader acquired the lock; never a missing media blob while
              // the manifest was readable.
              final missingPath = error.path;
              if (missingPath == null ||
                  !p.equals(p.normalize(missingPath), p.normalize(filePath))) {
                throw StateError(
                  'Torn read: manifest $filePath missing blob $missingPath',
                );
              }
            }
          }
        }
        return readsAttempted;
      });

      await writer;
      final readsAttempted = await reader;
      expect(readsAttempted, greaterThan(0));
      expect(_listTmpFiles(dir), isEmpty);
    },
  );

  test(
    'failed writes roll back staged and newly published media without damaging shared backups or poisoning queue',
    () async {
      final dir = Directory.systemTemp.createTempSync('generation-rollback-');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final sharedImg = Uint8List.fromList(
        List<int>.generate(4096, (i) => (i + 1) % 251),
      );
      final uniqueStageFailImg = Uint8List.fromList(
        List<int>.generate(4096, (i) => (i + 41) % 241),
      );
      final uniqueCommitFailImg = Uint8List.fromList(
        List<int>.generate(4096, (i) => (i + 83) % 239),
      );
      final blockedImg = Uint8List.fromList(
        List<int>.generate(4096, (i) => (i + 127) % 233),
      );

      final existing = GenerationDraftBackup.write(dir, {
        'label': 'existing',
        'sourceImage': sharedImg,
      });
      final mediaDir = Directory(p.join(dir.path, 'media'));
      final sharedDigest = sha256.convert(sharedImg).toString();
      final uniqueStageDigest = sha256.convert(uniqueStageFailImg).toString();
      final uniqueCommitDigest = sha256.convert(uniqueCommitFailImg).toString();
      final blockedDigest = sha256.convert(blockedImg).toString();

      // Failure during staging/encoding: staged temp files must be removed
      // and shared media must stay intact.
      expect(
        () => GenerationDraftBackup.write(dir, {
          'sourceImage': sharedImg,
          'maskImage': uniqueStageFailImg,
          'unencodable': DateTime(2026, 12, 25),
        }),
        throwsA(isA<JsonUnsupportedObjectError>()),
      );
      expect(
        File(p.join(mediaDir.path, uniqueStageDigest)).existsSync(),
        isFalse,
      );
      expect(File(p.join(mediaDir.path, sharedDigest)).existsSync(), isTrue);
      expect(_listTmpFiles(dir), isEmpty);
      expect(
        base64Decode(
          GenerationDraftBackup.read(existing)['sourceImage'] as String,
        ),
        equals(sharedImg),
      );

      // Failure mid-commit: block the second new media rename with a non-empty
      // directory of the same digest name so the first newly published media
      // blob must be rolled back while shared media remains untouched.
      final blockerDir = Directory(p.join(mediaDir.path, blockedDigest))
        ..createSync(recursive: true);
      File(p.join(blockerDir.path, 'keep')).writeAsBytesSync(const [1]);

      expect(
        () => GenerationDraftBackup.write(dir, {
          'sourceImage': sharedImg,
          'maskImage': uniqueCommitFailImg,
          'workflow': {'temporaryEnhanceSource': blockedImg},
        }),
        throwsA(isA<FileSystemException>()),
      );
      expect(
        File(p.join(mediaDir.path, uniqueCommitDigest)).existsSync(),
        isFalse,
      );
      expect(File(p.join(mediaDir.path, sharedDigest)).existsSync(), isTrue);
      expect(_listTmpFiles(dir), isEmpty);
      expect(
        base64Decode(
          GenerationDraftBackup.read(existing)['sourceImage'] as String,
        ),
        equals(sharedImg),
      );

      // A failing background write must not deadlock or poison subsequent
      // queued writes for the same directory.
      await expectLater(
        writeDraftBackupInBackground(dir.path, {
          'sourceImage': sharedImg,
          'maskImage': uniqueCommitFailImg,
          'workflow': {'temporaryEnhanceSource': blockedImg},
        }),
        throwsA(isA<FileSystemException>()),
      );

      blockerDir.deleteSync(recursive: true);

      final recoveredPath = await writeDraftBackupInBackground(dir.path, {
        'label': 'recovered',
        'sourceImage': sharedImg,
        'maskImage': uniqueCommitFailImg,
      });
      final recovered = GenerationDraftBackup.read(File(recoveredPath));
      expect(recovered['label'], 'recovered');
      expect(
        base64Decode(recovered['sourceImage'] as String),
        equals(sharedImg),
      );
      expect(
        base64Decode(recovered['maskImage'] as String),
        equals(uniqueCommitFailImg),
      );
      expect(_listTmpFiles(dir), isEmpty);
    },
  );

  test(
    'prune protects unpublished media while active temp files exist and recovers after they finish',
    () {
      final dir = Directory.systemTemp.createTempSync('generation-active-tmp-');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final keptImg = Uint8List.fromList([1, 2, 3, 4]);
      final unpublishedImg = Uint8List.fromList([9, 8, 7, 6]);
      final kept = GenerationDraftBackup.write(dir, {'sourceImage': keptImg});

      final mediaDir = Directory(p.join(dir.path, 'media'));
      final unpublishedDigest = sha256.convert(unpublishedImg).toString();
      final unpublishedFile = File(p.join(mediaDir.path, unpublishedDigest))
        ..writeAsBytesSync(unpublishedImg, flush: true);
      final activeTmp = File(p.join(mediaDir.path, 'in-flight.tmp'))
        ..writeAsBytesSync(const [42], flush: true);

      final duringInFlight = GenerationDraftBackup.prune(dir);
      expect(duringInFlight.deletedMedia, 0);
      expect(activeTmp.existsSync(), isTrue);
      expect(unpublishedFile.existsSync(), isTrue);

      activeTmp.deleteSync();
      final afterInFlight = GenerationDraftBackup.prune(dir);
      expect(afterInFlight.deletedMedia, 1);
      expect(unpublishedFile.existsSync(), isFalse);
      expect(
        base64Decode(GenerationDraftBackup.read(kept)['sourceImage'] as String),
        equals(keptImg),
      );
    },
  );

  test(
    'write does not mutate caller draft and heals a corrupted shared media blob',
    () {
      final dir = Directory.systemTemp.createTempSync('generation-heal-blob-');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final image = Uint8List.fromList(
        List<int>.generate(2048, (i) => (i * 11) % 251),
      );
      final callerDraft = <String, dynamic>{
        'sourceImage': image,
        'precise': <Map<String, dynamic>>[
          <String, dynamic>{'image': image},
        ],
        'vibes': <Map<String, dynamic>>[
          <String, dynamic>{'rawImageData': image},
        ],
        'workflow': <String, dynamic>{'temporaryEnhanceSource': image},
      };

      final first = GenerationDraftBackup.write(dir, callerDraft);
      expect(callerDraft['sourceImage'], same(image));
      expect((callerDraft['precise'] as List).first['image'], same(image));
      expect((callerDraft['vibes'] as List).first['rawImageData'], same(image));
      expect(
        (callerDraft['workflow'] as Map)['temporaryEnhanceSource'],
        same(image),
      );

      final digest = sha256.convert(image).toString();
      final blob = File(p.join(dir.path, 'media', digest));
      blob.writeAsBytesSync(const [0], flush: true);
      expect(() => GenerationDraftBackup.read(first), throwsFormatException);

      final second = GenerationDraftBackup.write(dir, callerDraft);
      expect(
        base64Decode(
          GenerationDraftBackup.read(first)['sourceImage'] as String,
        ),
        equals(image),
      );
      expect(
        base64Decode(
          GenerationDraftBackup.read(second)['sourceImage'] as String,
        ),
        equals(image),
      );
    },
  );
}

List<File> _listTmpFiles(Directory dir) {
  if (!dir.existsSync()) return const <File>[];
  return dir
      .listSync(recursive: true, followLinks: false)
      .whereType<File>()
      .where((f) => p.basename(f.path).endsWith('.tmp'))
      .toList();
}
