import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/core/utils/gallery_storage_layout.dart';
import 'package:nai_launcher/data/models/gallery/gallery_category.dart';
import 'package:nai_launcher/data/repositories/gallery_category_repository.dart';
import 'package:nai_launcher/data/repositories/gallery_folder_repository.dart';
import 'package:nai_launcher/data/services/gallery/gallery_delete_pool_store.dart';
import 'package:nai_launcher/data/services/gallery/gallery_trash_service.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _IsolatedPaths extends PathProviderPlatform {
  _IsolatedPaths(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async =>
      p.join(root, 'user-data');

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      p.join(root, 'documents');

  @override
  Future<String?> getTemporaryPath() async => p.join(root, 'temp');
}

Uint8List _solidPng(int width, int height, int r, int g, int b) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(r, g, b, 255));
  return Uint8List.fromList(img.encodePng(image, level: 1));
}

String _windowsVariant(String original) {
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const poolStore = GalleryDeletePoolStore();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await AppLogger.initialize(isTestEnvironment: true);
  });

  group('R1 delete pool active-source scope protection', () {
    late Directory sandbox;
    late Directory activeRoot;
    late Directory activeSiblingRoot;
    late Directory detachedRoot;
    late Directory outsideDir;
    late GalleryDataSource dataSource;
    late PathProviderPlatform previousPaths;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      sandbox = await Directory.systemTemp.createTemp('nai_r1_scope_');
      previousPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _IsolatedPaths(sandbox.path);

      activeRoot = await Directory(
        p.join(sandbox.path, 'active_gallery'),
      ).create(recursive: true);
      activeSiblingRoot = await Directory(
        p.join(sandbox.path, 'active_gallery_sibling'),
      ).create(recursive: true);
      detachedRoot = await Directory(
        p.join(sandbox.path, 'detached_source'),
      ).create(recursive: true);
      outsideDir = await Directory(
        p.join(sandbox.path, 'outside_user_docs'),
      ).create(recursive: true);

      Hive.init(p.join(sandbox.path, 'hive'));
      await Hive.openBox(StorageKeys.settingsBox);
      await Hive.box(
        StorageKeys.settingsBox,
      ).put(StorageKeys.imageSavePath, activeRoot.path);
      await GalleryFolderRepository.instance.setSourcePaths([
        activeRoot.path,
        detachedRoot.path,
      ]);

      await ConnectionPoolHolder.initialize(
        dbPath: p.join(sandbox.path, 'gallery.db'),
        maxConnections: 2,
      );
      dataSource = GalleryDataSource();
      await dataSource.initialize();
    });

    tearDown(() async {
      await dataSource.dispose();
      await ConnectionPoolHolder.dispose();
      await Hive.close();
      PathProviderPlatform.instance = previousPaths;
      await _deleteDirWithRetry(sandbox);
    });

    test(
      'startup cleanup preserves removed source, sibling prefix, traversal, outside, and non-image records while cleaning valid active entries',
      () async {
        final activePng = File(p.join(activeRoot.path, 'active.png'));
        final activeUpper = File(p.join(activeRoot.path, 'upper.PNG'));
        final activeJpg = File(p.join(activeRoot.path, 'photo.jpg'));
        final activeJpeg = File(p.join(activeRoot.path, 'photo.jpeg'));
        final activeWebp = File(p.join(activeRoot.path, 'photo.webp'));
        final activeGone = File(p.join(activeRoot.path, 'gone_active.png'));
        final activeTxt = File(p.join(activeRoot.path, 'note.txt'));
        final activeThumbFile = File(p.join(activeRoot.path, 'pic.thumb.jpg'));
        final thumbsDir = await Directory(
          p.join(activeRoot.path, '.thumbs'),
        ).create();
        final activeThumbDirFile = File(p.join(thumbsDir.path, 'cached.jpg'));

        final siblingPng = File(p.join(activeSiblingRoot.path, 'sibling.png'));
        final detachedPng = File(p.join(detachedRoot.path, 'detached.png'));
        final detachedGone = File(
          p.join(detachedRoot.path, 'gone_detached.png'),
        );
        final outsideTxt = File(p.join(outsideDir.path, 'important.txt'));
        final outsidePng = File(p.join(outsideDir.path, 'outside.png'));
        final traversalPath = p.join(
          activeRoot.path,
          '..',
          'detached_source',
          'traversal.png',
        );
        final traversalFile = File(p.normalize(traversalPath));
        const relativePath = 'relative_only.png';

        for (final file in [
          activePng,
          activeUpper,
          activeJpg,
          activeJpeg,
          activeWebp,
          activeThumbFile,
          activeThumbDirFile,
          siblingPng,
          detachedPng,
          outsidePng,
          traversalFile,
        ]) {
          await file.writeAsBytes(_solidPng(16, 16, 20, 40, 60));
        }
        await activeTxt.writeAsString('active non-image');
        await outsideTxt.writeAsString('outside document');

        await poolStore.addAll([
          activePng.path,
          activeUpper.path,
          activeJpg.path,
          activeJpeg.path,
          activeWebp.path,
          activeGone.path,
          activeTxt.path,
          activeThumbFile.path,
          activeThumbDirFile.path,
          siblingPng.path,
          detachedPng.path,
          detachedGone.path,
          outsideTxt.path,
          outsidePng.path,
          traversalPath,
          relativePath,
        ]);

        // 用户在重启前从图库来源中移除 detachedRoot。
        expect(
          await GalleryFolderRepository.instance.removeSourcePath(
            detachedRoot.path,
          ),
          isTrue,
        );

        final deletedCount =
            await GalleryTrashService.cleanupPendingFilesForActiveSources();

        expect(deletedCount, 6);
        for (final file in [
          activePng,
          activeUpper,
          activeJpg,
          activeJpeg,
          activeWebp,
        ]) {
          expect(await file.exists(), isFalse, reason: file.path);
        }

        // 已移除来源、库外、兄弟前缀、穿越路径、相对路径、非图库原图均保留文件与未确认池项。
        for (final file in [
          activeTxt,
          activeThumbFile,
          activeThumbDirFile,
          siblingPng,
          detachedPng,
          outsideTxt,
          outsidePng,
          traversalFile,
        ]) {
          expect(await file.exists(), isTrue, reason: file.path);
        }

        final remaining = await poolStore.load();
        expect(
          remaining,
          unorderedEquals([
            activeTxt.path,
            activeThumbFile.path,
            activeThumbDirFile.path,
            siblingPng.path,
            detachedPng.path,
            detachedGone.path,
            outsideTxt.path,
            outsidePng.path,
            traversalPath,
            relativePath,
          ]),
        );
      },
    );

    test(
      'direct cleanupPendingFiles without allowedRoots still skips non-image files',
      () async {
        final activePng = File(p.join(activeRoot.path, 'direct_ok.png'));
        final activeTxt = File(p.join(activeRoot.path, 'direct_note.txt'));
        final outsideTxt = File(p.join(outsideDir.path, 'direct_outside.txt'));
        await activePng.writeAsBytes(_solidPng(16, 16, 1, 2, 3));
        await activeTxt.writeAsString('keep me');
        await outsideTxt.writeAsString('keep outside');

        await poolStore.addAll([
          activePng.path,
          activeTxt.path,
          outsideTxt.path,
        ]);

        expect(await poolStore.cleanupPendingFiles(), 1);
        expect(await activePng.exists(), isFalse);
        expect(await activeTxt.exists(), isTrue);
        expect(await outsideTxt.exists(), isTrue);
        expect(
          await poolStore.load(),
          unorderedEquals([activeTxt.path, outsideTxt.path]),
        );
      },
    );

    test(
      'empty explicit source list deletes nothing even when imageSavePath is set',
      () async {
        final saveFile = File(p.join(activeRoot.path, 'in_save_root.png'));
        await saveFile.writeAsBytes(_solidPng(16, 16, 10, 80, 120));
        await poolStore.addAll([saveFile.path]);

        await GalleryFolderRepository.instance.setSourcePaths([]);

        expect(
          await GalleryTrashService.cleanupPendingFilesForActiveSources(),
          0,
        );
        expect(await saveFile.exists(), isTrue);
        expect(await poolStore.load(), [saveFile.path]);
      },
    );

    test(
      'startup cleanup protects replaced files (size/mtime and same-length preserved mtime) and legacy null stamps',
      () async {
        final replacedDiff = File(p.join(activeRoot.path, 'replaced_diff.png'));
        final replacedSame = File(p.join(activeRoot.path, 'replaced_same.png'));
        final legacyFile = File(p.join(activeRoot.path, 'legacy.png'));
        final normalFile = File(p.join(activeRoot.path, 'normal.png'));

        final fixedTime = DateTime.utc(2026, 6, 1, 12, 0, 0);
        await replacedDiff.writeAsBytes(_solidPng(16, 16, 1, 2, 3));
        await replacedSame.writeAsString('original');
        await replacedSame.setLastModified(fixedTime);
        await legacyFile.writeAsBytes(_solidPng(16, 16, 4, 5, 6));
        await normalFile.writeAsBytes(_solidPng(16, 16, 7, 8, 9));

        SharedPreferences.setMockInitialValues({
          StorageKeys.galleryDeletePool: jsonEncode([legacyFile.path]),
        });
        await poolStore.addAll([
          replacedDiff.path,
          replacedSame.path,
          normalFile.path,
        ]);

        final replacementDiffBytes = _solidPng(32, 32, 220, 30, 30);
        await replacedDiff.writeAsBytes(replacementDiffBytes);
        replacedDiff.setLastModifiedSync(
          DateTime.now().add(const Duration(seconds: 5)),
        );

        await replacedSame.writeAsString('replaced');
        await replacedSame.setLastModified(fixedTime);

        expect(
          await GalleryTrashService.cleanupPendingFilesForActiveSources(),
          1,
        );
        expect(await normalFile.exists(), isFalse);
        expect(await replacedDiff.readAsBytes(), replacementDiffBytes);
        expect(await replacedSame.readAsString(), 'replaced');
        expect(await legacyFile.exists(), isTrue);
        expect(
          await poolStore.load(),
          unorderedEquals([
            replacedDiff.path,
            replacedSame.path,
            legacyFile.path,
          ]),
        );

        // 明确主动删除同样不能绕过替换与旧版无特征保护。
        final trash = GalleryTrashService(restoreIndex: (_) async {});
        expect(
          await trash.purge([
            replacedDiff.path,
            replacedSame.path,
            legacyFile.path,
          ]),
          isEmpty,
        );
        expect(await replacedDiff.readAsBytes(), replacementDiffBytes);
        expect(await replacedSame.readAsString(), 'replaced');
        expect(await legacyFile.exists(), isTrue);
      },
    );

    test(
      'restored file from removed source survives cleanup and re-add; un-restored pending entry resumes eligibility only after re-add',
      () async {
        final restoreMe = File(p.join(detachedRoot.path, 'restore_me.png'));
        final stayPending = File(p.join(detachedRoot.path, 'stay_pending.png'));
        await restoreMe.writeAsBytes(_solidPng(16, 16, 15, 25, 35));
        await stayPending.writeAsBytes(_solidPng(16, 16, 45, 55, 65));

        for (final file in [restoreMe, stayPending]) {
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

        final trash = GalleryTrashService(
          restoreIndex: dataSource.batchRestoreDeleted,
        );
        await trash.delete([
          restoreMe.path,
          stayPending.path,
        ], markDeleted: dataSource.batchMarkAsDeleted);

        // 移除来源后自动清理：两个文件与 DB 软删标记、池记录都完整保留。
        expect(
          await GalleryFolderRepository.instance.removeSourcePath(
            detachedRoot.path,
          ),
          isTrue,
        );
        expect(
          await GalleryTrashService.cleanupPendingFilesForActiveSources(),
          0,
        );
        expect(await restoreMe.exists(), isTrue);
        expect(await stayPending.exists(), isTrue);
        expect(await dataSource.getImageIdByPath(restoreMe.path), isNull);
        expect(await dataSource.getImageIdByPath(stayPending.path), isNull);

        // 恢复其中一张，再重新加入该来源并执行启动清理。
        expect(await trash.restore([restoreMe.path]), [restoreMe.path]);
        expect(await dataSource.getImageIdByPath(restoreMe.path), isNotNull);
        expect(
          await GalleryFolderRepository.instance.addSourcePath(
            detachedRoot.path,
          ),
          isTrue,
        );

        expect(
          await GalleryTrashService.cleanupPendingFilesForActiveSources(),
          1,
        );
        expect(await restoreMe.exists(), isTrue);
        expect(await stayPending.exists(), isFalse);
        expect(await poolStore.load(), isEmpty);
      },
    );

    test(
      'direct imageSavePath change before migration and unmounted active root keep pending files intact',
      () async {
        final oldOutput = await Directory(
          p.join(sandbox.path, 'old_output'),
        ).create(recursive: true);
        final newOutput = await Directory(
          p.join(sandbox.path, 'new_output'),
        ).create(recursive: true);
        final oldFile = File(p.join(oldOutput.path, 'old_root.png'));
        await oldFile.writeAsBytes(_solidPng(16, 16, 90, 100, 110));

        final box = Hive.box(StorageKeys.settingsBox);
        await box.delete(StorageKeys.gallerySourcePaths);
        await box.put(StorageKeys.imageSavePath, oldOutput.path);
        await poolStore.addAll([oldFile.path]);

        // 未经迁移直接改写 imageSavePath：旧根目录不在当前活跃来源内，启动清理必须跳过。
        await box.put(StorageKeys.imageSavePath, newOutput.path);
        expect(
          await GalleryTrashService.cleanupPendingFilesForActiveSources(),
          0,
        );
        expect(await oldFile.exists(), isTrue);
        expect(await poolStore.load(), [oldFile.path]);

        // 活跃来源目录暂不可用（如移动盘未挂载）时，不应将池项误作 notFound 清理。
        final unmountedPath = p.join(sandbox.path, 'unmounted_drive');
        final unmountedEntry = p.join(unmountedPath, 'pending.png');
        await poolStore.addAll([unmountedEntry]);
        await GalleryFolderRepository.instance.setSourcePaths([unmountedPath]);
        expect(
          await GalleryTrashService.cleanupPendingFilesForActiveSources(),
          0,
        );
        expect(
          await poolStore.load(),
          unorderedEquals([oldFile.path, unmountedEntry]),
        );
      },
    );

    test(
      'recognizeMovedArchive + startup cleanup handles relocated archive safely',
      () async {
        final oldUncat = await Directory(
          galleryUncategorizedPath(activeRoot.path),
        ).create(recursive: true);
        final legacyFile = File(p.join(oldUncat.path, 'legacy.png'));
        final normalFile = File(p.join(oldUncat.path, 'normal.png'));
        await legacyFile.writeAsBytes(_solidPng(16, 16, 10, 10, 100));
        await normalFile.writeAsBytes(_solidPng(16, 16, 100, 10, 10));

        for (final file in [legacyFile, normalFile]) {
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
        await dataSource.batchMarkAsDeleted([legacyFile.path, normalFile.path]);

        final categories = GalleryCategoryRepository.forTesting();
        await categories.saveCategories([
          GalleryCategory.create(
            name: galleryUncategorizedFolderName,
            folderPath: galleryUncategorizedFolderName,
          ),
        ]);

        SharedPreferences.setMockInitialValues({
          StorageKeys.galleryDeletePool: jsonEncode([legacyFile.path]),
        });
        await poolStore.addAll([normalFile.path]);

        final newOutput = await Directory(
          p.join(sandbox.path, 'relocated_output'),
        ).create(recursive: true);
        final newUncat = await oldUncat.rename(
          galleryUncategorizedPath(newOutput.path),
        );
        final movedLegacy = File(p.join(newUncat.path, 'legacy.png'));
        final movedNormal = File(p.join(newUncat.path, 'normal.png'));
        await Hive.box(
          StorageKeys.settingsBox,
        ).put(StorageKeys.imageSavePath, newOutput.path);

        expect(await categories.recognizeMovedArchive(), isTrue);
        expect(
          await GalleryTrashService.cleanupPendingFilesForActiveSources(),
          1,
        );
        expect(await movedNormal.exists(), isFalse);
        expect(await movedLegacy.exists(), isTrue);
        expect(await poolStore.load(), [movedLegacy.path]);
      },
    );

    test(
      'default library (unset imageSavePath & sourcePaths) still cleans its own pending files while protecting outside paths',
      () async {
        final box = Hive.box(StorageKeys.settingsBox);
        await box.delete(StorageKeys.imageSavePath);
        await box.delete(StorageKeys.gallerySourcePaths);
        await box.delete(StorageKeys.galleryExtraRoots);

        final defaultImagesRoot = await GalleryFolderRepository.instance
            .getRootPath();
        expect(defaultImagesRoot, isNotNull);
        final defaultUncat = Directory(
          galleryUncategorizedPath(defaultImagesRoot!),
        );
        final createdUncat = !await defaultUncat.exists();
        if (createdUncat) {
          await defaultUncat.create(recursive: true);
        }
        final testSubdir = await defaultUncat.createTemp('r1_default_');
        addTearDown(() async {
          await _deleteDirWithRetry(testSubdir);
          if (createdUncat &&
              await defaultUncat.exists() &&
              await defaultUncat.list().isEmpty) {
            await defaultUncat.delete();
          }
        });
        final defaultPng = File(p.join(testSubdir.path, 'default.png'));
        final outsidePng = File(p.join(outsideDir.path, 'outside_default.png'));
        await defaultPng.writeAsBytes(_solidPng(16, 16, 50, 150, 200));
        await outsidePng.writeAsBytes(_solidPng(16, 16, 200, 150, 50));

        await poolStore.addAll([defaultPng.path, outsidePng.path]);

        expect(
          await GalleryTrashService.cleanupPendingFilesForActiveSources(),
          1,
        );
        expect(await defaultPng.exists(), isFalse);
        expect(await outsidePng.exists(), isTrue);
        expect(await poolStore.load(), [outsidePng.path]);
      },
    );

    test(
      'explicit confirmed purge still deletes matching pending file in removed source, while skipping directory and mismatched replacement',
      () async {
        final detachedConfirmed = File(
          p.join(detachedRoot.path, 'confirmed.png'),
        );
        final dirAsFile = Directory(p.join(activeRoot.path, 'dir_entry.png'));
        await detachedConfirmed.writeAsBytes(_solidPng(16, 16, 80, 90, 100));
        await dirAsFile.create();
        await poolStore.addAll([detachedConfirmed.path]);
        final prefs = await SharedPreferences.getInstance();
        final savedPool =
            jsonDecode(prefs.getString(StorageKeys.galleryDeletePool)!)
                as Map<String, dynamic>;

        SharedPreferences.setMockInitialValues({
          StorageKeys.galleryDeletePool: jsonEncode({
            detachedConfirmed.path: savedPool[detachedConfirmed.path],
            dirAsFile.path: '1:1',
          }),
        });

        expect(
          await GalleryFolderRepository.instance.removeSourcePath(
            detachedRoot.path,
          ),
          isTrue,
        );

        // 启动自动清理跳过已移除来源与目录条目。
        expect(
          await GalleryTrashService.cleanupPendingFilesForActiveSources(),
          0,
        );
        expect(await detachedConfirmed.exists(), isTrue);
        expect(await dirAsFile.exists(), isTrue);

        // 用户在删除池明确确认主动删除时，匹配特征的原件仍可删除，目录仍被跳过。
        final trash = GalleryTrashService(restoreIndex: (_) async {});
        expect(await trash.purge([detachedConfirmed.path, dirAsFile.path]), [
          detachedConfirmed.path,
        ]);
        expect(await detachedConfirmed.exists(), isFalse);
        expect(await dirAsFile.exists(), isTrue);
        expect(await poolStore.load(), [dirAsFile.path]);
      },
    );

    test(
      'fail-closed when settingsBox is closed or allowed roots cannot be resolved',
      () async {
        final activePng = File(p.join(activeRoot.path, 'fail_closed.png'));
        await activePng.writeAsBytes(_solidPng(16, 16, 12, 34, 56));
        await poolStore.addAll([activePng.path]);

        expect(
          await GalleryTrashService.cleanupPendingFilesForActiveSources(
            loadAllowedRoots: () async => null,
          ),
          0,
        );
        expect(await activePng.exists(), isTrue);

        await Hive.close();
        expect(
          await GalleryTrashService.cleanupPendingFilesForActiveSources(),
          0,
        );
        expect(await activePng.exists(), isTrue);
        expect(await poolStore.load(), [activePng.path]);

        // 恢复打开以便 tearDown 正常收尾。
        await Hive.openBox(StorageKeys.settingsBox);
      },
    );

    test('Windows path variants cannot bypass removed-source guard', () async {
      final detachedPng = File(p.join(detachedRoot.path, 'variant.png'));
      final activePng = File(p.join(activeRoot.path, 'active_variant.png'));
      await detachedPng.writeAsBytes(_solidPng(16, 16, 33, 44, 55));
      await activePng.writeAsBytes(_solidPng(16, 16, 66, 77, 88));

      final detachedVariant = _windowsVariant(detachedPng.path);
      final activeVariant = _windowsVariant(activePng.path);
      await poolStore.addAll([detachedVariant, activeVariant]);

      expect(
        await GalleryFolderRepository.instance.removeSourcePath(
          _windowsVariant(detachedRoot.path),
        ),
        isTrue,
      );

      expect(
        await GalleryTrashService.cleanupPendingFilesForActiveSources(),
        1,
      );
      expect(await activePng.exists(), isFalse);
      expect(await detachedPng.exists(), isTrue);
      expect(await poolStore.load(), [detachedVariant]);
    }, skip: !Platform.isWindows);
  });
}
