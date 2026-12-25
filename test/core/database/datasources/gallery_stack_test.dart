import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/database/datasources/gallery_stack_index.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/services/gallery/gallery_recipe.dart';
import 'package:nai_launcher/presentation/providers/bulk_operation_provider.dart';
import 'package:nai_launcher/presentation/providers/gallery_stacks_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Map<String, dynamic> _params(int seed) => {
  'prompt': 'sky, 1.1::clouds::',
  'uc': 'noise',
  'seed': seed,
  'sampler': 'k_euler',
  'steps': 24,
  'scale': 5.0,
  'width': 832,
  'height': 1216,
  'model': 'nai-diffusion-5-full',
  'noise_schedule': 'karras',
  'v4_prompt': {
    'caption': {
      'char_captions': [
        {
          'char_caption': 'red',
          'centers': [
            {'x': 0.2, 'y': 0.4},
          ],
        },
      ],
    },
  },
};

void main() {
  test(
    'ignore only main seed and per-file provenance, including nested comments',
    () {
      String? key(Object? comment) => galleryRecipeKey({
        'raw_json': jsonEncode(comment),
        'has_metadata': 1,
      });
      final first = key(_params(1));
      expect(first, isNotNull);
      expect(
        key({
          'Comment': jsonEncode({
            ..._params(27),
            'signed_hash': 'abc',
            'generation_time': 12,
          }),
        }),
        first,
      );
      expect(key(Map.fromEntries(_params(9).entries.toList().reversed)), first);
      for (final delta in [
        {'prompt': '1.1::clouds::, sky'},
        {'prompt': 'sky, 1.2::clouds::'},
        {'uc': 'different'},
        {'sampler': 'k_dpm'},
        {'steps': 23},
        {'scale': 5.1},
        {'height': 1344},
        {'noise_schedule': 'native'},
        {'model': 'nai-diffusion-5-curated'},
        {'cfg_rescale': 0.3},
        {'unrecognized_future_option': true},
        {'extra_noise_seed': 78},
        {
          'v4_prompt': {
            'caption': {
              'char_captions': [
                {
                  'char_caption': 'red',
                  'centers': [
                    {'x': 0.3, 'y': 0.4},
                  ],
                },
              ],
            },
          },
        },
      ]) {
        final changed = key({..._params(1), ...delta});
        expect(changed, isNotNull, reason: '$delta');
        expect(changed, isNot(first), reason: '$delta');
      }
      for (final delta in [
        {'prompt': ''},
        {'model': null},
        {'uc': null},
        {'steps': 0},
        {'strength': .5},
        {
          'reference_strength_multiple': [.44],
        },
        {'use_precise_ref': true},
      ]) {
        expect(key({..._params(1), ...delta}), isNull);
      }
      expect(key({'prompt': 'sky'}), isNull);
      expect(key('broken'), isNull);
      expect(
        key({
          ..._params(1),
          'reference_image_multiple': ['A' * 80],
        }),
        isNot(
          key({
            ..._params(1),
            'reference_image_multiple': ['B' * 80],
          }),
        ),
      );
    },
  );

  test('infill and image-to-image requests need comparable input pixels', () {
    String? key(Map<String, dynamic> options) => galleryRecipeKey({
      'raw_json': jsonEncode({
        'Comment': jsonEncode({..._params(7), ...options}),
      }),
      'has_metadata': 1,
    });
    for (final action in [
      {'request_type': 'NativeInfillingRequest'},
      {'action': 'infill'},
      {'action': 'inpaint'},
    ]) {
      expect(key(action), isNull);
      expect(key({...action, 'image': 'A' * 80}), isNull);
      expect(key({...action, 'mask': 'B' * 80}), isNull);
      final both = {...action, 'image': 'A' * 80, 'mask': 'B' * 80};
      expect(key(both), isNotNull);
      expect(key({...both, 'seed': 99}), key(both));
      expect(key({...both, 'mask': 'C' * 80}), isNot(key(both)));
    }
    expect(
      key({
        'img2img': {'strength': 0.5},
      }),
      isNull,
    );
    expect(key({'img2img': true}), isNull);
    expect(key({'img2img': false}), isNotNull);
    expect(key({'img2img': null}), isNotNull);
    expect(
      key({
        'img2img': {'strength': 0.5},
        'image': 'A' * 80,
      }),
      isNotNull,
    );
  });

  test(
    'SQL queue resumes, rejects stale hashes and keeps manual changes across scans and undo',
    () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      SharedPreferences.setMockInitialValues({});
      await AppLogger.initialize(isTestEnvironment: true);
      final dir = await Directory.systemTemp.createTemp('gallery_stacks_');
      await ConnectionPoolHolder.initialize(
        dbPath: '${dir.path}/isolated.db',
        maxConnections: 3,
      );
      final ds = GalleryDataSource();
      await ds.initialize();
      final container = ProviderContainer();
      final s = container.read(galleryStacksProvider);
      final history = container.read(bulkOperationNotifierProvider.notifier);
      addTearDown(() async {
        container.dispose();
        await ds.dispose();
        await ConnectionPoolHolder.dispose();
        await dir.delete(recursive: true);
      });

      Future<int> add(int i, {String? prompt}) async {
        final time = DateTime(2025, i + 1);
        final id = await ds.upsertImage(
          filePath: 'f$i',
          fileName: '$i.png',
          fileSize: 8000 + i,
          width: 832,
          height: 1216,
          createdAt: time,
          modifiedAt: time,
        );
        final raw = jsonEncode({
          ..._params(i),
          if (prompt != null) 'prompt': prompt,
        });
        await ds.upsertMetadata(
          id,
          NaiImageMetadata.fromNaiComment({
            'Comment': raw,
            'Software': 'NovelAI',
          }, rawJson: raw),
        );
        return id;
      }

      Future<void> waitFor(bool Function() condition) async {
        for (var i = 0; i < 400; i++) {
          if (condition()) return;
          if (s.failed) fail('index failed');
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
        fail('timed out: ${s.remaining}/${s.total} ${s.book.sizes}');
      }

      for (var i = 0; i < 3; i++) {
        await add(i);
      }
      final batch = await ds.execute('read', GalleryStackIndex.batch);
      await add(2, prompt: 'other');
      await ds.executeWrite(
        'stale',
        (db) => GalleryStackIndex.commit(db, batch, galleryRecipeBatch(batch)),
      );
      expect(await ds.execute('pending', GalleryStackIndex.progress), (3, 1));
      await s.pause(true);
      s.refresh();
      await waitFor(() => s.book.sizes.isNotEmpty);
      expect(s.remaining, 1);
      expect(s.book.sizes.values.single, 2);
      await s.pause(false);
      await waitFor(() => s.remaining == 0);
      await add(3);
      s.refresh();
      await waitFor(() => s.book.ids.length == 3);
      final auto = s.book.idFor('f0')!;
      expect(s.book.idFor('f2'), isNull);
      await history.editStack(s.pin(auto, 'f1'));
      expect(s.book.pins[auto], 'f1');
      await history.editStack(s.merge({'f0', 'f2'}, 'f2'));
      final manual = s.book.idFor('f2')!;
      expect(manual, isNot(auto));
      expect(s.book.pins[manual], 'f2');
      expect(s.book.sizes[auto], 2);
      await history.undo();
      expect(s.book.idFor('f0'), auto);
      expect(s.book.idFor('f2'), isNull);
      await history.redo();
      expect(s.book.idFor('f2'), manual);
      await history.editStack(s.detach({'f1', 'f3'}));
      await add(1);
      await add(4);
      s.rebuild();
      await waitFor(() => s.total == 5 && s.remaining == 0);
      expect(s.book.idFor('f1'), isNull);
      expect(s.book.idFor('f3'), isNull);
      expect(s.book.idFor('f0'), manual);
      expect(s.book.pins[manual], 'f2');
      await ds.executeWrite(
        'softDelete',
        (db) => db.rawUpdate(
          "UPDATE gallery_images SET is_deleted=1 WHERE file_path='f2'",
        ),
      );
      expect(await ds.execute('members', GalleryStackIndex.members), isEmpty);
      await ds.executeWrite(
        'restore',
        (db) => db.rawUpdate(
          "UPDATE gallery_images SET is_deleted=0 WHERE file_path='f2'",
        ),
      );
      expect(
        (await ds.execute('members', GalleryStackIndex.members)).length,
        2,
      );
      await ds.executeWrite('schema', GalleryStackIndex.initialize);
      expect(await ds.execute('pending', GalleryStackIndex.progress), (5, 0));
      expect(
        (await ds.execute('members', GalleryStackIndex.members)).length,
        2,
      );
      await expectLater(
        history.editStack(s.merge({'f0', 'no-such-file'}, 'f0')),
        throwsA(anyOf(isA<Exception>(), isA<StateError>())),
      );
      expect(
        (await ds.execute('members', GalleryStackIndex.members)).length,
        2,
      );
    },
  );
}
