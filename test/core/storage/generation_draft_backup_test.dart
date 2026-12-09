import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
      final sharedImg = Uint8List.fromList(List<int>.generate(4096, (i) => i % 199));
      final oldOnlyImg = Uint8List.fromList(List<int>.generate(4096, (i) => (i + 7) % 197));
      final newestOnlyImg = Uint8List.fromList(List<int>.generate(4096, (i) => (i + 13) % 193));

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
      final mediaFiles = Directory(p.join(dir.path, 'media'))
          .listSync()
          .whereType<File>()
          .toList();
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
      final imgBytes = Uint8List.fromList(List<int>.generate(6000, (i) => i % 241));
      final imgB64 = base64Encode(imgBytes);
      final viewerPayload = {
        'fields': {'prompt': '1girl'},
        'sourceImage': imgB64,
        'maskImage': null,
        'vibes': [
          {
            'id': 'v1',
            'rawImageData': imgB64,
            'thumbnail': imgB64,
          },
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
}
