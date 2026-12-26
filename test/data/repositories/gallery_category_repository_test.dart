import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/core/utils/gallery_storage_layout.dart';
import 'package:nai_launcher/data/models/gallery/gallery_category.dart';
import 'package:nai_launcher/data/repositories/gallery_category_repository.dart';
import 'package:nai_launcher/data/repositories/gallery_folder_repository.dart';
import 'package:nai_launcher/data/services/gallery/gallery_delete_pool_store.dart';
import 'package:nai_launcher/data/services/gallery/gallery_file_changes.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory hiveTempDir;
  late Directory galleryRoot;
  late GalleryCategoryRepository repository;

  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    hiveTempDir = await Directory.systemTemp.createTemp(
      'nai_launcher_gallery_category_hive_',
    );
    galleryRoot = await Directory.systemTemp.createTemp(
      'nai_launcher_gallery_category_root_',
    );
    Hive.init(hiveTempDir.path);
    await Hive.openBox(StorageKeys.settingsBox);
    await Hive.box(
      StorageKeys.settingsBox,
    ).put(StorageKeys.imageSavePath, galleryRoot.path);
    repository = GalleryCategoryRepository.instance;
  });

  tearDown(() async {
    await Hive.close();
    if (await hiveTempDir.exists()) {
      await hiveTempDir.delete(recursive: true);
    }
    if (await galleryRoot.exists()) {
      await galleryRoot.delete(recursive: true);
    }
  });

  test(
    'sync does not recreate a category deleted while keeping its folder',
    () async {
      final folder = Directory(
        '${galleryRoot.path}${Platform.pathSeparator}keep',
      );
      await folder.create();

      final category = GalleryCategory.create(name: 'keep', folderPath: 'keep');

      final deleted = await repository.deleteCategory(category, [
        category,
      ], deleteFolder: false);
      expect(deleted, isTrue);

      final syncedCategories = await repository.syncWithFileSystem(const []);

      expect(syncedCategories.map((c) => c.folderPath), [
        galleryUncategorizedFolderName,
      ]);
      expect(await folder.exists(), isTrue);
    },
  );

  test(
    'new external source counts files in its root and descendants once',
    () async {
      final source = await Directory(
        p.join(hiveTempDir.path, 'source'),
      ).create();
      final album = await Directory(p.join(source.path, 'album')).create();
      await File(p.join(source.path, 'root.PNG')).create();
      await File(p.join(album.path, 'child.webp')).create();
      await Hive.box(
        StorageKeys.settingsBox,
      ).put(StorageKeys.galleryExtraRoots, [source.path]);
      final first = await repository.syncWithFileSystem([]);
      final root = first.singleWhere((c) => c.folderPath == source.path);
      expect(root.imageCount, 2);
      expect(first.singleWhere((c) => c.parentId == root.id).imageCount, 1);
      final refreshed = await repository.syncWithFileSystem(first);
      expect(refreshed.singleWhere((c) => c.id == root.id).imageCount, 2);
    },
  );

  test(
    'reloading folder counts excludes gallery thumbnails from every level',
    () async {
      final album = await Directory(p.join(galleryRoot.path, 'album')).create();
      final child = await Directory(p.join(album.path, 'child')).create();
      for (final folder in [album, child]) {
        await File(p.join(folder.path, 'art.png')).create();
        final cache = await Directory(p.join(folder.path, '.thumbs')).create();
        await File(p.join(cache.path, 'encoded.jpg')).create();
        await File(p.join(folder.path, 'art.thumb.jpg')).create();
      }
      final categories = await repository.syncWithFileSystem([]);
      final category = categories.singleWhere((c) => c.name == 'album');
      expect(await repository.countImagesInCategory(category), 2);
      expect(
        await repository.countImagesInCategory(
          category,
          includeDescendants: false,
        ),
        1,
      );
      expect(category.imageCount, 2);
      await repository.saveCategories([
        for (final entry in categories) entry.updateImageCount(53),
      ]);
      final stored = (await repository.loadCategories()).singleWhere(
        (c) => c.id == category.id,
      );
      expect(await repository.countImagesInCategory(stored), 2);
    },
  );

  test(
    'file events recount only their own folder and aggregate ancestors',
    () async {
      final parent = await Directory(
        p.join(galleryRoot.path, 'parent'),
      ).create();
      final sub = await Directory(p.join(parent.path, 'sub')).create();
      final other = await Directory(p.join(galleryRoot.path, 'other')).create();
      await File(p.join(sub.path, 'old.png')).create();
      final initial = await repository.syncWithFileSystem([]);
      final added = await File(p.join(sub.path, 'new.png')).create();
      // Deliberately omit this event: a local update must not enumerate it.
      await File(p.join(other.path, 'unreported.png')).create();
      final updated = await repository.syncChangedPaths(
        initial,
        GalleryFileChanges()..files.add(added.path),
      );
      final byName = {for (final category in updated) category.name: category};
      expect(byName['sub']!.imageCount, 2);
      expect(byName['parent']!.imageCount, 2);
      expect(byName['other']!.imageCount, 0);
      expect(byName['sub']!.id, initial.firstWhere((c) => c.name == 'sub').id);
    },
  );

  test(
    'directory moves preserve category IDs; deleted subtrees disappear',
    () async {
      final old = await Directory(p.join(galleryRoot.path, 'old')).create();
      final sub = await Directory(p.join(old.path, 'sub')).create();
      await File(p.join(sub.path, 'a.png')).create();
      final initial = await repository.syncWithFileSystem([]);
      final target = p.join(galleryRoot.path, 'new');
      await old.rename(target);
      final changes = GalleryFileChanges()
        ..directories.addAll([old.path, target])
        ..directoryMoves[old.path] = target;
      final moved = await repository.syncChangedPaths(initial, changes);
      expect(
        moved.firstWhere((c) => c.name == 'new').id,
        initial.firstWhere((c) => c.name == 'old').id,
      );
      expect(
        moved.firstWhere((c) => c.name == 'sub').id,
        initial.firstWhere((c) => c.name == 'sub').id,
      );
      await Directory(target).delete(recursive: true);
      final removed = await repository.syncChangedPaths(
        moved,
        GalleryFileChanges()..directories.add(target),
      );
      expect(removed.any((c) => c.name == 'new' || c.name == 'sub'), isFalse);
    },
  );

  test(
    'sync discovers a single default folder and keeps historical paths and ids',
    () async {
      final old = GalleryCategory.create(
        name: '2026-10-01',
        folderPath: '2026-10-01',
      );
      final original = File(
        p.join(galleryRoot.path, old.folderPath, 'old.png'),
      );
      await original.create(recursive: true);
      await original.writeAsString('old bytes');
      final once = await repository.syncWithFileSystem([old]);
      final twice = await repository.syncWithFileSystem(once);
      expect(
        twice.where((c) => isGalleryUncategorizedFolder(c.folderPath)),
        hasLength(1),
      );
      expect(
        twice.firstWhere((c) => c.id == old.id).folderPath,
        old.folderPath,
      );
      expect(await original.readAsString(), 'old bytes');
      expect(
        await Directory(galleryUncategorizedPath(galleryRoot.path)).exists(),
        isTrue,
      );
    },
  );

  test('moveImageToCategory 成功移动图片到分类目录', () async {
    final srcFile = File(
      '${galleryRoot.path}${Platform.pathSeparator}test_move.png',
    );
    await srcFile.writeAsString('image data');

    final category = GalleryCategory.create(
      name: 'subcat',
      folderPath: 'subcat',
    );
    final result = await repository.moveImageToCategory(srcFile.path, category);

    expect(result, isNotNull);
    expect(await srcFile.exists(), isFalse);
    expect(await File(result!).exists(), isTrue);
  });

  test('外部源图片移入分类不再被拒绝', () async {
    final extraRoot = await Directory.systemTemp.createTemp('nai_extra_root_');
    addTearDown(() async {
      if (await extraRoot.exists()) await extraRoot.delete(recursive: true);
    });

    // 登记为 extra root
    await Hive.box(
      StorageKeys.settingsBox,
    ).put(StorageKeys.galleryExtraRoots, [extraRoot.path]);

    final extImg = File(
      '${extraRoot.path}${Platform.pathSeparator}external_img.png',
    );
    await extImg.writeAsString('external content');

    final category = GalleryCategory.create(
      name: 'target',
      folderPath: 'target',
    );
    final result = await repository.moveImageToCategory(extImg.path, category);

    expect(result, isNotNull);
    expect(await extImg.exists(), isFalse);
    expect(await File(result!).exists(), isTrue);
  });

  test('copyImageToCategory 复制图片到分类，源文件依然保留', () async {
    final srcFile = File(
      '${galleryRoot.path}${Platform.pathSeparator}test_copy.png',
    );
    await srcFile.writeAsString('image to copy');

    final category = GalleryCategory.create(
      name: 'copy_target',
      folderPath: 'copy_target',
    );
    final result = await repository.copyImageToCategory(srcFile.path, category);

    expect(result, isNotNull);
    expect(await srcFile.exists(), isTrue);
    expect(await File(result!).exists(), isTrue);
  });

  test('目标分类为外部图库源时允许 move 与 copy', () async {
    final extDir = await Directory.systemTemp.createTemp('nai_ext_target_');
    addTearDown(() async {
      if (await extDir.exists()) await extDir.delete(recursive: true);
    });

    // 绝对路径 folderPath 视为 external
    final externalCat = GalleryCategory.create(
      name: 'ExternalCat',
      folderPath: extDir.path,
    );
    expect(externalCat.isExternal, isTrue);

    // 1. move 到外部分类
    final srcFileMove = File(
      '${galleryRoot.path}${Platform.pathSeparator}src_for_ext_move.png',
    );
    await srcFileMove.writeAsString('data move');

    final moveRes = await repository.moveImageToCategory(
      srcFileMove.path,
      externalCat,
    );
    expect(moveRes, isNotNull);
    expect(await srcFileMove.exists(), isFalse);
    expect(await File(moveRes!).exists(), isTrue);
    expect(p.isWithin(extDir.path, moveRes), isTrue);

    // 2. copy 到外部分类
    final srcFileCopy = File(
      '${galleryRoot.path}${Platform.pathSeparator}src_for_ext_copy.png',
    );
    await srcFileCopy.writeAsString('data copy');

    final copyRes = await repository.copyImageToCategory(
      srcFileCopy.path,
      externalCat,
    );
    expect(copyRes, isNotNull);
    expect(await srcFileCopy.exists(), isTrue);
    expect(await File(copyRes!).exists(), isTrue);
    expect(p.isWithin(extDir.path, copyRes), isTrue);
  });

  group('delete pool migration protection', () {
    const poolStore = GalleryDeletePoolStore();
    late Directory dbTempDir;
    late Directory newOutputDir;
    late GalleryDataSource dataSource;

    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      await AppLogger.initialize(isTestEnvironment: true);
    });

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      dbTempDir = await Directory.systemTemp.createTemp(
        'nai_launcher_gallery_cat_pool_db_',
      );
      newOutputDir = await Directory(
        p.join(dbTempDir.path, 'new_output'),
      ).create(recursive: true);
      await GalleryFolderRepository.instance.ensureSourcesMigrated();
      await ConnectionPoolHolder.initialize(
        dbPath: p.join(dbTempDir.path, 'gallery.db'),
        maxConnections: 2,
      );
      dataSource = GalleryDataSource();
      await dataSource.initialize();
    });

    tearDown(() async {
      await dataSource.dispose();
      await ConnectionPoolHolder.dispose();
      await _deleteDirWithRetry(dbTempDir);
    });

    test(
      'recognizeMovedArchive keeps legacy null-stamp pool entry protected from cleanup',
      () async {
        final oldUncat = await Directory(
          galleryUncategorizedPath(galleryRoot.path),
        ).create(recursive: true);
        final legacyFile = File(p.join(oldUncat.path, 'legacy_protected.png'));
        await legacyFile.writeAsBytes(List<int>.filled(64, 7));
        final stat = await legacyFile.stat();

        final imageId = await dataSource.upsertImage(
          filePath: legacyFile.path,
          fileName: p.basename(legacyFile.path),
          fileSize: stat.size,
          width: 24,
          height: 24,
          createdAt: stat.modified,
          modifiedAt: stat.modified,
        );
        await dataSource.batchMarkAsDeleted([legacyFile.path]);

        final categories = GalleryCategoryRepository.forTesting();
        await categories.saveCategories([
          GalleryCategory.create(
            name: galleryUncategorizedFolderName,
            folderPath: galleryUncategorizedFolderName,
          ),
        ]);

        // 旧版 v0 列表格式（无文件特征）在迁移前后都不得获得物理删除授权
        SharedPreferences.setMockInitialValues({
          StorageKeys.galleryDeletePool: jsonEncode([legacyFile.path]),
        });
        expect(await poolStore.cleanupPendingFiles(), 0);
        expect(await legacyFile.exists(), isTrue);

        final newUncat = await oldUncat.rename(
          galleryUncategorizedPath(newOutputDir.path),
        );
        final movedFile = File(p.join(newUncat.path, 'legacy_protected.png'));
        await Hive.box(
          StorageKeys.settingsBox,
        ).put(StorageKeys.imageSavePath, newOutputDir.path);

        expect(await categories.recognizeMovedArchive(), isTrue);
        final row = await dataSource.readImageForManagement(imageId);
        expect(row?.filePath, movedFile.path);
        expect(row?.isDeleted, isTrue);
        expect(await poolStore.load(), [movedFile.path]);

        expect(await poolStore.cleanupPendingFiles(), 0);
        expect(await movedFile.exists(), isTrue);
        expect(await poolStore.load(), [movedFile.path]);
      },
    );

    test(
      'recognizeMovedArchive preserves replaced file stamp while cleaning unreplaced pending file',
      () async {
        final oldUncat = await Directory(
          galleryUncategorizedPath(galleryRoot.path),
        ).create(recursive: true);
        final replacedFile = File(p.join(oldUncat.path, 'replaced.png'));
        final normalFile = File(p.join(oldUncat.path, 'normal.png'));
        await replacedFile.writeAsBytes(List<int>.filled(96, 3));
        await normalFile.writeAsBytes(List<int>.filled(48, 5));

        final replacedStat = await replacedFile.stat();
        final normalStat = await normalFile.stat();

        for (final entry in [
          (replacedFile, replacedStat),
          (normalFile, normalStat),
        ]) {
          await dataSource.upsertImage(
            filePath: entry.$1.path,
            fileName: p.basename(entry.$1.path),
            fileSize: entry.$2.size,
            width: 32,
            height: 32,
            createdAt: entry.$2.modified,
            modifiedAt: entry.$2.modified,
          );
        }
        await dataSource.batchMarkAsDeleted([
          replacedFile.path,
          normalFile.path,
        ]);

        final categories = GalleryCategoryRepository.forTesting();
        await categories.saveCategories([
          GalleryCategory.create(
            name: galleryUncategorizedFolderName,
            folderPath: galleryUncategorizedFolderName,
          ),
        ]);

        // replacedFile 池特征为旧值（模拟已被替换），normalFile 为当前文件真实特征
        SharedPreferences.setMockInitialValues({
          StorageKeys.galleryDeletePool: jsonEncode({
            replacedFile.path: '12:1000',
            normalFile.path:
                '${normalStat.size}:${normalStat.modified.microsecondsSinceEpoch}',
          }),
        });

        final newUncat = await oldUncat.rename(
          galleryUncategorizedPath(newOutputDir.path),
        );
        final movedReplaced = File(p.join(newUncat.path, 'replaced.png'));
        final movedNormal = File(p.join(newUncat.path, 'normal.png'));
        await Hive.box(
          StorageKeys.settingsBox,
        ).put(StorageKeys.imageSavePath, newOutputDir.path);

        expect(await categories.recognizeMovedArchive(), isTrue);
        expect(await poolStore.cleanupPendingFiles(), 1);
        expect(await movedNormal.exists(), isFalse);
        expect(await movedReplaced.exists(), isTrue);
        expect(await poolStore.load(), [movedReplaced.path]);
      },
    );

    test(
      'renameCategory preserves legacy null-stamp and replaced pending files',
      () async {
        final oldDir = await Directory(
          p.join(galleryRoot.path, 'cat_before'),
        ).create(recursive: true);
        final legacyFile = File(p.join(oldDir.path, 'legacy.png'));
        final replacedFile = File(p.join(oldDir.path, 'replaced.png'));
        final normalFile = File(p.join(oldDir.path, 'normal.png'));
        await legacyFile.writeAsBytes(List<int>.filled(32, 1));
        await replacedFile.writeAsBytes(List<int>.filled(32, 2));
        await normalFile.writeAsBytes(List<int>.filled(32, 3));

        for (final file in [legacyFile, replacedFile, normalFile]) {
          final stat = await file.stat();
          await dataSource.upsertImage(
            filePath: file.path,
            fileName: p.basename(file.path),
            fileSize: stat.size,
            width: 16,
            height: 16,
            createdAt: stat.modified,
            modifiedAt: stat.modified,
          );
        }
        await dataSource.batchMarkAsDeleted([
          legacyFile.path,
          replacedFile.path,
          normalFile.path,
        ]);

        SharedPreferences.setMockInitialValues({
          StorageKeys.galleryDeletePool: jsonEncode([legacyFile.path]),
        });
        await poolStore.addAll([replacedFile.path, normalFile.path]);

        // 替换 replacedFile 后重命名分类目录
        await replacedFile.writeAsBytes(List<int>.filled(128, 9));
        replacedFile.setLastModifiedSync(
          DateTime.now().add(const Duration(seconds: 5)),
        );

        final category = GalleryCategory.create(
          name: 'cat_before',
          folderPath: 'cat_before',
        );
        final renamed = await repository.renameCategory(category, 'cat_after', [
          category,
        ]);
        expect(renamed, isNotNull);

        final movedLegacy = File(
          p.join(galleryRoot.path, 'cat_after', 'legacy.png'),
        );
        final movedReplaced = File(
          p.join(galleryRoot.path, 'cat_after', 'replaced.png'),
        );
        final movedNormal = File(
          p.join(galleryRoot.path, 'cat_after', 'normal.png'),
        );

        expect(await poolStore.cleanupPendingFiles(), 1);
        expect(await movedNormal.exists(), isFalse);
        expect(await movedLegacy.exists(), isTrue);
        expect(await movedReplaced.exists(), isTrue);
        expect(await movedReplaced.length(), 128);
        expect(
          await poolStore.load(),
          unorderedEquals([movedLegacy.path, movedReplaced.path]),
        );
      },
    );
  });
}

Future<void> _deleteDirWithRetry(Directory directory) async {
  for (var attempt = 0; attempt < 10; attempt++) {
    try {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
      return;
    } on FileSystemException {
      if (attempt == 9) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}
