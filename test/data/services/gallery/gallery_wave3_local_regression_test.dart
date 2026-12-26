import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/database_manager.dart';
import 'package:nai_launcher/core/database/database_providers.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/database/datasources/gallery_stack_index.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/data/repositories/gallery_folder_repository.dart';
import 'package:nai_launcher/data/services/gallery/gallery_delete_pool_store.dart';
import 'package:nai_launcher/data/services/gallery/gallery_file_changes.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:nai_launcher/data/services/gallery/gallery_sort.dart';
import 'package:nai_launcher/data/services/gallery/gallery_stream_scanner.dart';
import 'package:nai_launcher/data/services/gallery/gallery_trash_service.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';
import 'package:nai_launcher/presentation/providers/gallery_trash_provider.dart';

import '../../../helpers/gallery_test_directory.dart';

class _StubDatabaseManager implements DatabaseManager {
  _StubDatabaseManager(this._gallery);
  final GalleryDataSource _gallery;

  @override
  T? getDataSource<T>(String name) =>
      name == 'gallery' && _gallery is T ? _gallery as T : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<int> _makePng(int width, int height, int r, int g, int b) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  return img.encodePng(image);
}

String _windowsCaseAndSlashVariant(String original) {
  final swapped = original.replaceAll(r'\', '/');
  if (Platform.isWindows && swapped.length >= 2 && swapped[1] == ':') {
    final drive = swapped[0];
    final flipped = drive == drive.toUpperCase()
        ? drive.toLowerCase()
        : drive.toUpperCase();
    return '$flipped${swapped.substring(1)}';
  }
  return swapped;
}

void main() {
  late Directory tempDir;
  late Directory rootA;
  late Directory rootB;
  late GalleryDataSource dataSource;
  late LocalGalleryServiceImpl service;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await AppLogger.initialize(isTestEnvironment: true);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('nai_wave3_gallery_');
    rootA = await Directory(p.join(tempDir.path, 'rootA')).create();
    rootB = await Directory(p.join(tempDir.path, 'rootB')).create();

    Hive.init(p.join(tempDir.path, 'hive'));
    final box = await Hive.openBox(StorageKeys.settingsBox);
    await box.put(StorageKeys.imageSavePath, rootA.path);

    await ConnectionPoolHolder.initialize(
      dbPath: p.join(tempDir.path, 'gallery.db'),
      maxConnections: 2,
    );

    dataSource = GalleryDataSource();
    await dataSource.initialize();
    service = LocalGalleryServiceImpl(
      dataSource: dataSource,
      filterService: GalleryFilterService(dataSource),
    );
  });

  tearDown(() async {
    await service.dispose();
    await dataSource.dispose();
    await ConnectionPoolHolder.dispose();
    await Hive.close();
    await deleteGalleryTestDirectory(tempDir);
  });

  test(
    'C17: purge removes deleted DB row so moving same-name favorite stays visible',
    () async {
      final folderA = await Directory(p.join(rootA.path, 'FolderA')).create();
      final folderB = await Directory(p.join(rootA.path, 'FolderB')).create();
      final oldTarget = File(p.join(folderB.path, 'same.png'))
        ..writeAsBytesSync(_makePng(32, 32, 200, 0, 0));
      final favSource = File(p.join(folderA.path, 'same.png'))
        ..writeAsBytesSync(_makePng(64, 48, 0, 120, 220));

      final oldId = await dataSource.upsertImage(
        filePath: oldTarget.path,
        fileName: 'same.png',
        fileSize: oldTarget.lengthSync(),
        width: 32,
        height: 32,
        createdAt: oldTarget.lastModifiedSync(),
        modifiedAt: oldTarget.lastModifiedSync(),
      );
      final favId = await dataSource.upsertImage(
        filePath: favSource.path,
        fileName: 'same.png',
        fileSize: favSource.lengthSync(),
        width: 64,
        height: 48,
        createdAt: favSource.lastModifiedSync(),
        modifiedAt: favSource.lastModifiedSync(),
        isFavorite: true,
      );

      const pool = GalleryDeletePoolStore();
      final trash = GalleryTrashService(
        restoreIndex: dataSource.batchRestoreDeleted,
        purgeIndex: dataSource.purgeDeletedImageRowsByPaths,
      );
      await trash.delete([
        oldTarget.path,
      ], markDeleted: dataSource.batchMarkAsDeleted);
      final purged = await trash.purge([oldTarget.path]);
      expect(purged, [oldTarget.path]);
      expect(await oldTarget.exists(), isFalse);
      expect(await dataSource.readImageForManagement(oldId), isNull);

      final moved = await GalleryFolderRepository.instance.moveImageToFolder(
        favSource.path,
        folderB.path,
      );
      expect(moved, isTrue);

      final after = await dataSource.getImageById(favId);
      expect(after, isNotNull);
      expect(after!.filePath, oldTarget.path);
      expect(after.isFavorite, isTrue);
      expect(after.width, 64);
      expect(after.height, 48);
      expect(await pool.load(), isEmpty);
    },
  );

  test(
    'C18: external directory move event relocates both DB index and delete pool',
    () async {
      final oldDir = await Directory(p.join(rootA.path, 'OldDir')).create();
      final softDeleted = File(p.join(oldDir.path, 'deleted.png'))
        ..writeAsBytesSync(_makePng(24, 24, 10, 10, 10));
      final id = await dataSource.upsertImage(
        filePath: softDeleted.path,
        fileName: 'deleted.png',
        fileSize: softDeleted.lengthSync(),
        width: 24,
        height: 24,
        createdAt: softDeleted.lastModifiedSync(),
        modifiedAt: softDeleted.lastModifiedSync(),
      );

      const pool = GalleryDeletePoolStore();
      final trash = GalleryTrashService(
        restoreIndex: dataSource.batchRestoreDeleted,
        purgeIndex: dataSource.purgeDeletedImageRowsByPaths,
      );
      await trash.delete([
        softDeleted.path,
      ], markDeleted: dataSource.batchMarkAsDeleted);

      final newDirPath = p.join(rootA.path, 'NewDir');
      await oldDir.rename(newDirPath);
      final changes = GalleryFileChanges()
        ..add(
          FileSystemMoveEvent(oldDir.path, true, newDirPath),
          root: rootA.path,
        );

      await GalleryStreamScanner.instance(
        dataSource: dataSource,
      ).indexChangedPaths([
        softDeleted.path,
        p.join(newDirPath, 'deleted.png'),
      ], directoryMoves: changes.directoryMoves);

      final expectedNewPath = p.join(newDirPath, 'deleted.png');
      final relocated = await dataSource.readImageForManagement(id);
      expect(relocated?.filePath, expectedNewPath);
      expect(relocated?.isDeleted, isTrue);
      expect(await pool.load(), [expectedNewPath]);

      final purged = await trash.purge([expectedNewPath]);
      expect(purged, [expectedNewPath]);
      expect(await File(expectedNewPath).exists(), isFalse);
      expect(await dataSource.readImageForManagement(id), isNull);
    },
  );

  test(
    'C19: equal-count offline rename/replacement triggers startup scan',
    () async {
      final file1 = File(p.join(rootA.path, 'one.png'))
        ..writeAsBytesSync(_makePng(16, 16, 255, 0, 0));
      final file2 = File(p.join(rootA.path, 'two.png'))
        ..writeAsBytesSync(_makePng(16, 16, 0, 255, 0));
      final baseTime = DateTime.utc(2026, 8, 1, 12);
      file1.setLastModifiedSync(baseTime);
      file2.setLastModifiedSync(baseTime);

      final favId = await dataSource.upsertImage(
        filePath: file1.path,
        fileName: 'one.png',
        fileSize: file1.lengthSync(),
        width: 16,
        height: 16,
        createdAt: baseTime,
        modifiedAt: baseTime,
        isFavorite: true,
        lastScannedAt: baseTime,
      );
      await dataSource.upsertImage(
        filePath: file2.path,
        fileName: 'two.png',
        fileSize: file2.lengthSync(),
        width: 16,
        height: 16,
        createdAt: baseTime,
        modifiedAt: baseTime,
        lastScannedAt: baseTime,
      );

      // 离线改名（总数仍为 2，但路径变化）
      final renamed = File(p.join(rootA.path, 'one_renamed.png'));
      await file1.rename(renamed.path);
      renamed.setLastModifiedSync(baseTime);

      await service.initialize();
      for (var i = 0; i < 40; i++) {
        final moved = await dataSource.getImageById(favId);
        if (moved?.filePath == renamed.path) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      final moved = await dataSource.getImageById(favId);
      expect(moved?.filePath, renamed.path);
      expect(moved?.isFavorite, isTrue);
    },
  );

  test(
    'C20: getTimelineForFilter and queryRecords hide Windows case/slash deleted variants',
    () async {
      final active = File(p.join(rootA.path, 'keep.png'))
        ..writeAsBytesSync(_makePng(16, 16, 0, 200, 0));
      final deleted = File(p.join(rootA.path, 'drop.png'))
        ..writeAsBytesSync(_makePng(16, 16, 200, 0, 0));

      await dataSource.upsertImage(
        filePath: active.path,
        fileName: 'keep.png',
        fileSize: active.lengthSync(),
        createdAt: active.lastModifiedSync(),
        modifiedAt: active.lastModifiedSync(),
      );
      await dataSource.upsertImage(
        filePath: _windowsCaseAndSlashVariant(deleted.path),
        fileName: 'drop.png',
        fileSize: deleted.lengthSync(),
        createdAt: deleted.lastModifiedSync(),
        modifiedAt: deleted.lastModifiedSync(),
      );
      await dataSource.batchMarkAsDeleted([deleted.path]);

      await service.initialize();
      final timeline = await service.getTimelineForFilter(
        const FilterCriteria(),
      );
      final page = await service.queryRecords(
        const FilterCriteria(),
        limit: 10,
      );

      expect(timeline.map((e) => p.basename(e.path)), ['keep.png']);
      expect(page.records.map((r) => p.basename(r.path)), ['keep.png']);
      expect(page.totalCount, 1);
    },
    skip: !Platform.isWindows,
  );

  test(
    'C23: detaching pinned cover clears binding and undo refuses soft-deleted cover',
    () async {
      final imgA = File(p.join(rootA.path, 'stack_a.png'))
        ..writeAsBytesSync(_makePng(16, 16, 10, 20, 30));
      final imgB = File(p.join(rootA.path, 'stack_b.png'))
        ..writeAsBytesSync(_makePng(16, 16, 40, 50, 60));
      final idA = await dataSource.upsertImage(
        filePath: imgA.path,
        fileName: 'stack_a.png',
        fileSize: imgA.lengthSync(),
        createdAt: imgA.lastModifiedSync(),
        modifiedAt: imgA.lastModifiedSync(),
      );
      await dataSource.upsertImage(
        filePath: imgB.path,
        fileName: 'stack_b.png',
        fileSize: imgB.lengthSync(),
        createdAt: imgB.lastModifiedSync(),
        modifiedAt: imgB.lastModifiedSync(),
      );

      const stackKey = 'm:wave3-test';
      await dataSource.executeWrite(
        'mergeAndPin',
        (db) => GalleryStackIndex.edit(
          db,
          paths: {imgA.path, imgB.path},
          assign: stackKey,
          group: stackKey,
          cover: imgA.path,
        ),
      );
      await dataSource.executeWrite(
        'detachA',
        (db) => GalleryStackIndex.edit(db, paths: {imgA.path}, assign: ''),
      );
      await dataSource.executeWrite(
        'rejoinA',
        (db) =>
            GalleryStackIndex.edit(db, paths: {imgA.path}, assign: stackKey),
      );
      final members = await dataSource.execute(
        'members',
        GalleryStackIndex.members,
      );
      expect(
        members.where((row) => row['pinned'] == 1),
        isEmpty,
        reason: '移出后再合组不得复活过期封面绑定',
      );

      await dataSource.executeWrite(
        'pinB',
        (db) => GalleryStackIndex.edit(
          db,
          paths: {imgB.path},
          group: stackKey,
          cover: imgB.path,
        ),
      );
      final pinUndoA = await dataSource.executeWrite(
        'rePinA',
        (db) => GalleryStackIndex.edit(
          db,
          paths: {imgA.path},
          group: stackKey,
          cover: imgA.path,
        ),
      );
      // 软删旧封面 B 后撤销另一张活跃图 A 的改封面操作：
      // 撤销应成功且不得把封面重新指向已软删的 B。
      await dataSource.batchMarkAsDeleted([imgB.path]);
      await dataSource.executeWrite(
        'undoPinA',
        (db) => GalleryStackIndex.undo(db, pinUndoA),
      );
      final coverAfterUndo = await dataSource.execute(
        'checkCover',
        (db) => db.query(
          'gallery_stack_covers',
          where: 'stack = ?',
          whereArgs: [stackKey],
        ),
      );
      expect(coverAfterUndo, isEmpty);
      expect(idA, isPositive);
    },
  );

  test(
    'C24: category filter anchors to root/segments and cache distinguishes equal-count sets',
    () async {
      final animeA = await Directory(p.join(rootA.path, 'anime')).create();
      final otherAnimeA = await Directory(
        p.join(rootA.path, 'other_anime'),
      ).create();
      final animeB = await Directory(p.join(rootB.path, 'anime')).create();

      final f1 = File(p.join(animeA.path, 'a.png'))..writeAsBytesSync([1]);
      final f2 = File(p.join(otherAnimeA.path, 'b.png'))..writeAsBytesSync([2]);
      final f3 = File(p.join(animeB.path, 'c.png'))..writeAsBytesSync([3]);

      final filter = GalleryFilterService(dataSource);
      final absResult = await filter.applyFilters([
        f1,
        f2,
        f3,
      ], FilterCriteria(categoryFolderPath: animeA.path));
      expect(absResult.files.map((f) => f.path), [f1.path]);

      final relResult = await filter.applyFilters([
        f1,
        f2,
      ], const FilterCriteria(categoryFolderPath: 'anime'));
      expect(relResult.files.map((f) => f.path), [f1.path]);

      final sameCountOther = await filter.applyFilters([
        f2,
        f3,
      ], const FilterCriteria(categoryFolderPath: 'anime'));
      expect(sameCountOther.files.map((f) => f.path), [f3.path]);
    },
  );

  test(
    'C25: queryRecords caches sort order across pages and converges missing count',
    () async {
      final files = <File>[];
      final baseTime = DateTime.utc(2026, 8, 5, 10);
      for (var i = 0; i < 5; i++) {
        final f = File(p.join(rootA.path, 'p$i.png'))
          ..writeAsBytesSync(_makePng(16, 16, i * 40, 10, 20));
        f.setLastModifiedSync(baseTime.add(Duration(minutes: i)));
        files.add(f);
        await dataSource.upsertImage(
          filePath: f.path,
          fileName: 'p$i.png',
          fileSize: f.lengthSync(),
          createdAt: f.lastModifiedSync(),
          modifiedAt: f.lastModifiedSync(),
        );
      }

      await service.initialize();
      service.sortComparisonsForTesting = 0;
      final page1 = await service.queryRecords(
        const FilterCriteria(),
        offset: 0,
        limit: 2,
        sort: const GallerySort.modifiedAtDesc(),
      );
      final comparesAfterPage1 = service.sortComparisonsForTesting;
      final page2 = await service.queryRecords(
        const FilterCriteria(),
        offset: 2,
        limit: 2,
        sort: const GallerySort.modifiedAtDesc(),
      );
      expect(service.sortComparisonsForTesting, comparesAfterPage1);
      expect(page1.records.length, 2);
      expect(page2.records.length, 2);

      // 缺失一个文件后，总数与 nextOffset 必须收敛
      await files[3].delete();
      final afterDelete1 = await service.queryRecords(
        const FilterCriteria(),
        offset: 0,
        limit: 2,
        sort: const GallerySort.modifiedAtDesc(),
      );
      final afterDelete2 = await service.queryRecords(
        const FilterCriteria(),
        offset: afterDelete1.nextOffset ?? 0,
        limit: 2,
        sort: const GallerySort.modifiedAtDesc(),
      );
      expect(afterDelete1.records.length + afterDelete2.records.length, 4);
      expect(afterDelete2.totalCount, 4);
      expect(afterDelete2.nextOffset, isNull);
    },
  );

  test(
    'D16: trash timeline hides replaced file with stale dims and releaseReplaced protects it',
    () async {
      final normal = File(p.join(rootA.path, 'normal_deleted.png'))
        ..writeAsBytesSync(_makePng(32, 32, 10, 10, 10));
      final replaced = File(p.join(rootA.path, 'replaced_deleted.png'))
        ..writeAsBytesSync(_makePng(100, 100, 200, 10, 10));

      for (final entry in [(normal, 32), (replaced, 100)]) {
        await dataSource.upsertImage(
          filePath: entry.$1.path,
          fileName: p.basename(entry.$1.path),
          fileSize: entry.$1.lengthSync(),
          width: entry.$2,
          height: entry.$2,
          createdAt: entry.$1.lastModifiedSync(),
          modifiedAt: entry.$1.lastModifiedSync(),
        );
      }

      const pool = GalleryDeletePoolStore();
      final trash = GalleryTrashService(
        restoreIndex: dataSource.batchRestoreDeleted,
        purgeIndex: dataSource.purgeDeletedImageRowsByPaths,
      );
      await trash.delete([
        normal.path,
        replaced.path,
      ], markDeleted: dataSource.batchMarkAsDeleted);

      // 原件被不同大小的新图替换
      replaced.writeAsBytesSync(_makePng(24, 24, 10, 20, 240));
      replaced.setLastModifiedSync(DateTime.utc(2026, 1, 1));

      final container = ProviderContainer(
        overrides: [
          databaseManagerProvider.overrideWith(
            (ref) async => _StubDatabaseManager(dataSource),
          ),
        ],
      );
      addTearDown(container.dispose);

      final timeline = await container.read(
        galleryTrashTimelineProvider.future,
      );
      expect(timeline.map((e) => p.basename(e.path)), ['normal_deleted.png']);

      // purge 保护新文件不被删除；restore 拒绝把新文件绑回旧软删记录；releaseReplaced 安全解除失效授权与旧 DB 行
      final restored = await trash.restore([replaced.path]);
      expect(restored, isEmpty);
      expect(await pool.load(), contains(replaced.path));
      expect(await dataSource.getImageIdByPath(replaced.path), isNull);

      final purged = await trash.purge([normal.path, replaced.path]);
      expect(purged, [normal.path]);
      expect(await normal.exists(), isFalse);
      expect(await replaced.exists(), isTrue);

      final released = await trash.releaseReplaced([replaced.path]);
      expect(released, [replaced.path]);
      expect(await replaced.exists(), isTrue);
      expect(await pool.load(), isEmpty);
    },
  );

  test(
    'C18/C19/C20 reverse audit: hidden dir move ignored, rollback preserves error, Windows alias upsert deduplicates',
    () async {
      final srcDir = await Directory(p.join(rootA.path, 'Visible')).create();
      final hiddenDest = p.join(rootA.path, '.hidden');
      final changes = GalleryFileChanges()
        ..add(
          FileSystemMoveEvent(srcDir.path, true, hiddenDest),
          root: rootA.path,
        );
      expect(changes.directoryMoves, isEmpty);

      final rolledBack = <String>[];
      await expectLater(
        () => GalleryDeletePoolStore.relocateDirectoryWithIndex(
          relocateIndex: (oldRoot, newRoot, _) async {
            rolledBack.add('$oldRoot->$newRoot');
            throw StateError('index move failed');
          },
          oldRoot: srcDir.path,
          newRoot: p.join(rootA.path, 'Moved'),
        ),
        throwsA(isA<StateError>()),
      );
      expect(rolledBack, hasLength(1));

      if (Platform.isWindows) {
        final f = File(p.join(rootA.path, 'alias_upsert.png'))
          ..writeAsBytesSync(_makePng(16, 16, 30, 40, 50));
        final id1 = await dataSource.upsertImage(
          filePath: f.path,
          fileName: 'alias_upsert.png',
          fileSize: f.lengthSync(),
          createdAt: f.lastModifiedSync(),
          modifiedAt: f.lastModifiedSync(),
        );
        final id2 = await dataSource.upsertImage(
          filePath: _windowsCaseAndSlashVariant(f.path),
          fileName: 'alias_upsert.png',
          fileSize: f.lengthSync(),
          createdAt: f.lastModifiedSync(),
          modifiedAt: f.lastModifiedSync(),
        );
        expect(id2, id1);
      }
    },
  );
}
