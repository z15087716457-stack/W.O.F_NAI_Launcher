import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/database/base_data_source.dart'
    show DataSourceOperationException;
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/database/datasources/gallery_stack_index.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/core/utils/gallery_path_utils.dart';
import 'package:nai_launcher/data/services/gallery/gallery_recipe.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';
import 'package:nai_launcher/presentation/providers/bulk_operation_provider.dart';
import 'package:nai_launcher/presentation/providers/gallery_stacks_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;
  final ds = GalleryDataSource();
  late GalleryStacks stacks;
  late ProviderContainer scope;
  late BulkOperationNotifier history;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
    await AppLogger.initialize(isTestEnvironment: true);
    dir = await Directory.systemTemp.createTemp('gallery_stack_edit_');
    await ConnectionPoolHolder.initialize(
      dbPath: '${dir.path}/isolated.db',
      maxConnections: 3,
    );
    await ds.initialize();
  });
  tearDownAll(() async {
    await ds.dispose();
    await ConnectionPoolHolder.dispose();
    await dir.delete(recursive: true);
  });
  setUp(() {
    scope = ProviderContainer();
    stacks = scope.read(galleryStacksProvider);
    history = scope.read(bulkOperationNotifierProvider.notifier);
  });
  tearDown(() => scope.dispose());

  Future<int> add(String path) => ds.upsertImage(
    filePath: path,
    fileName: path,
    fileSize: 100,
    createdAt: DateTime(2025),
    modifiedAt: DateTime(2025),
  );
  Future<GalleryStackBook> persisted() async =>
      GalleryStackBook(await ds.execute('members', GalleryStackIndex.members));

  test(
    'migration invalidates v1 automatic results once but keeps pins, manual edits and exclusions',
    () async {
      for (final p in ['a', 'b', 'c', 'd', 'e']) {
        await add(p);
      }
      await history.editStack(stacks.merge({'a', 'b'}, 'b'));
      final id = stacks.book.idFor('a')!;
      await history.editStack(stacks.detach({'c'}));
      await ds.executeWrite('simulateV1', (db) async {
        await db.rawDelete(
          "DELETE FROM gallery_meta WHERE key='stack_recipe_v2'",
        );
        await db.rawUpdate(
          "UPDATE gallery_stack_index SET recipe='old',pending=0",
        );
      });
      expect((await persisted()).idFor('d'), 'old');
      await ds.executeWrite('upgrade', GalleryStackIndex.initialize);
      final after = await persisted();
      expect(after.idFor('d'), isNull);
      expect(after.idFor('a'), id);
      expect(after.pins[id], 'b');
      final batch = await ds.execute('queued', GalleryStackIndex.batch);
      expect(batch.length, greaterThanOrEqualTo(5));
      await ds.executeWrite(
        'rescan',
        (db) => GalleryStackIndex.commit(db, batch, galleryRecipeBatch(batch)),
      );
      await ds.executeWrite(
        'simulateValidGroup',
        (db) => db.rawUpdate(
          "UPDATE gallery_stack_index SET recipe='valid' WHERE image_id IN (SELECT id FROM gallery_images WHERE file_path IN ('c','d','e'))",
        ),
      );
      await ds.dispose();
      await ConnectionPoolHolder.dispose();
      await ConnectionPoolHolder.initialize(
        dbPath: '${dir.path}/isolated.db',
        maxConnections: 3,
      );
      await ds.initialize();
      final reopened = await persisted();
      expect(reopened.idFor('c'), isNull);
      expect(reopened.idFor('d'), 'valid');
      expect(reopened.pins[id], 'b');
      expect((await ds.execute('pending', GalleryStackIndex.progress)).$2, 0);
    },
  );

  test(
    'adding a filtered match never replaces a hidden pin, even on redo',
    () async {
      for (final p in ['pin', 'older', 'newer', 'added']) {
        await add(p);
      }
      await history.editStack(stacks.merge({'pin', 'older', 'newer'}, 'pin'));
      final id = stacks.book.idFor('pin')!;
      final visible = stacks.book.project([
        GalleryTimelineEntry(path: 'older', modifiedAt: DateTime(2024)),
        GalleryTimelineEntry(path: 'newer', modifiedAt: DateTime(2025)),
      ])[id]!;
      expect(visible.partial, isTrue);
      expect(visible.cover.path, 'newer');
      await history.editStack(
        stacks.merge(
          {...visible.paths, 'added'},
          visible.cover.path,
          destination: id,
        ),
      );
      expect((await persisted()).pins[id], 'pin');
      await history.undo();
      expect(stacks.book.idFor('added'), isNull);
      await history.redo();
      expect((await persisted()).pins[id], 'pin');
      expect(stacks.book.sizes[id], 4);
    },
  );

  test(
    'redo follows image IDs after rename and aborts atomically on removal',
    () async {
      await add('left');
      final original = await add('right');
      await history.editStack(stacks.merge({'left', 'right'}, 'right'));
      final id = stacks.book.idFor('left')!;
      await ds.updateFilePath(original, 'renamed');
      await history.undo();
      expect(await add('right'), isNot(original));
      await history.redo();
      expect(stacks.book.idFor('right'), isNull);
      expect(stacks.book.idFor('renamed'), id);
      expect(stacks.book.pins[id], 'renamed');
      await history.undo();
      await ds.executeWrite(
        'removeOriginal',
        (db) =>
            db.rawDelete('DELETE FROM gallery_images WHERE id=?', [original]),
      );
      await add('renamed');
      await history.redo();
      final state = scope.read(bulkOperationNotifierProvider);
      expect(state.error?.code, BulkOperationErrorCode.redoFailed);
      expect(state.canRedo, isTrue);
      final current = await persisted();
      expect(current.idFor('renamed'), isNull);
      expect(current.idFor('right'), isNull);
      final assigned = await ds.execute(
        'manual',
        (db) => db.rawQuery(
          'SELECT 1 FROM gallery_stack_index WHERE manual=?',
          [id],
        ),
      );
      expect(assigned, isEmpty);
    },
  );

  test(
    'Windows aliases resolve as one image for edit, pin, detach and undo',
    () async {
      const real = r'C:\A图\ÄBC.png', alias = r'\\?\c:\a图\äbc.PNG';
      if (!Platform.isWindows) {
        expect(galleryFilePathsEqual(real, alias), isFalse);
        await add(real);
        await add(alias);
        await history.editStack(stacks.merge({real, alias}, real));
        expect(stacks.book.idFor(real), isNotNull);
        expect(stacks.book.idFor(real), stacks.book.idFor(alias));
        return;
      }
      expect(galleryFilePathsEqual(real, alias), isTrue);
      await add(real);
      await add('other');
      await history.editStack(stacks.merge({alias, 'other'}, null));
      final id = stacks.book.idFor(real)!;
      expect(stacks.book.pins[id], isNull);
      await history.editStack(stacks.pin(id, 'C:/A图/äBC.png'));
      expect(stacks.book.pins[id], galleryFilePathKey(real));
      await history.editStack(stacks.detach({alias}));
      expect(stacks.book.idFor(real), isNull);
      await history.undo();
      expect(stacks.book.idFor(real), id);
      await expectLater(
        history.editStack(stacks.merge({real, alias}, real)),
        throwsA(isA<DataSourceOperationException>()),
      );
      expect((await persisted()).idFor(real), id);
    },
  );
}
