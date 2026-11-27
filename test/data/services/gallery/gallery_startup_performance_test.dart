import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:nai_launcher/core/cache/thumbnail_cache_service.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/data/models/gallery/local_image_record.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:nai_launcher/data/services/gallery/scan_state_manager.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';

void main() {
  group('Gallery startup stutter prevention regressions', () {
    late Directory tempDir;
    late GalleryDataSource dataSource;

    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      await AppLogger.initialize(isTestEnvironment: true);
    });

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp(
        'gallery_startup_perf_test_',
      );
      final hivePath = p.join(tempDir.path, 'hive');
      await Directory(hivePath).create(recursive: true);
      Hive.init(hivePath);
      await Hive.openBox(StorageKeys.settingsBox);

      await ConnectionPoolHolder.initialize(
        dbPath: p.join(tempDir.path, 'gallery.db'),
        maxConnections: 2,
      );
      dataSource = GalleryDataSource();
      await dataSource.initialize();
    });

    tearDown(() async {
      await Hive.close();
      await dataSource.dispose();
      await ConnectionPoolHolder.dispose();
      if (await tempDir.exists()) {
        await _deleteDirectoryWithRetry(tempDir);
      }
    });

    test(
      'countImagesInRoots excludes removed roots, sibling prefix dirs, and soft-deleted rows while handling LIKE wildcards',
      () async {
        final activeRoot = Directory(p.join(tempDir.path, '01_gallery_100%'));
        final siblingRoot = Directory(
          p.join(tempDir.path, '01_gallery_100%_extra'),
        );
        final removedRoot = Directory(p.join(tempDir.path, 'old_removed_root'));
        await activeRoot.create(recursive: true);
        await siblingRoot.create(recursive: true);
        await removedRoot.create(recursive: true);

        final now = DateTime(2026, 11, 27, 12);
        Future<void> seed(String filePath, {bool deleted = false}) async {
          await dataSource.upsertImage(
            filePath: filePath,
            fileName: p.basename(filePath),
            fileSize: 128,
            createdAt: now,
            modifiedAt: now,
            metadataStatus: MetadataStatus.success,
            lastScannedAt: now,
          );
          if (deleted) {
            await dataSource.markAsDeleted(filePath);
          }
        }

        await seed(p.join(activeRoot.path, 'a.png'));
        await seed(p.join(activeRoot.path, 'sub', 'b.png'));
        await seed(p.join(activeRoot.path, 'deleted.png'), deleted: true);
        await seed(p.join(siblingRoot.path, 'sibling.png'));
        await seed(p.join(removedRoot.path, 'legacy.png'));

        // 全库未删有 4 条，但当前源内只有 2 条
        expect(await dataSource.countImages(), 4);
        expect(await dataSource.countImagesInRoots([activeRoot.path]), 2);
        expect(
          await dataSource.countImagesInRoots([
            activeRoot.path,
            removedRoot.path,
          ]),
          3,
        );
      },
    );

    test(
      'LocalGalleryServiceImpl skips startup full scan when configured-root DB count matches despite removed-root history',
      () async {
        final activeRoot = Directory(p.join(tempDir.path, 'active_gallery'));
        final removedRoot = Directory(p.join(tempDir.path, 'removed_gallery'));
        await activeRoot.create(recursive: true);
        await removedRoot.create(recursive: true);

        final imageA = File(p.join(activeRoot.path, 'a.png'));
        final imageB = File(p.join(activeRoot.path, 'nested', 'b.png'));
        await imageA.writeAsBytes(const [1, 2, 3, 4]);
        await imageB.parent.create(recursive: true);
        await imageB.writeAsBytes(const [5, 6, 7, 8]);
        // .thumbs 目录应被剪枝跳过，不计入原图
        final thumb = File(
          p.join(activeRoot.path, '.thumbs', 'a.png.small.thumb.jpg'),
        );
        await thumb.parent.create(recursive: true);
        await thumb.writeAsBytes(const [9, 10]);

        final now = DateTime(2026, 11, 27, 12);
        for (final file in [imageA, imageB]) {
          final stat = await file.stat();
          await dataSource.upsertImage(
            filePath: file.path,
            fileName: p.basename(file.path),
            fileSize: stat.size,
            createdAt: stat.modified,
            modifiedAt: stat.modified,
            metadataStatus: MetadataStatus.success,
            lastScannedAt: now,
          );
        }
        // 已移除源的 3 条历史记录留在库内
        for (var i = 0; i < 3; i++) {
          await dataSource.upsertImage(
            filePath: p.join(removedRoot.path, 'old_$i.png'),
            fileName: 'old_$i.png',
            fileSize: 64,
            createdAt: now,
            modifiedAt: now,
            metadataStatus: MetadataStatus.success,
            lastScannedAt: now,
          );
        }

        await Hive.box(
          StorageKeys.settingsBox,
        ).put(StorageKeys.gallerySourcePaths, [activeRoot.path]);

        final statuses = <ScanStatus>[];
        final sub = ScanStateManager.instance.statusStream.listen(statuses.add);
        addTearDown(sub.cancel);

        final service = LocalGalleryServiceImpl(
          dataSource: dataSource,
          filterService: GalleryFilterService(dataSource),
        );
        final files = await service.initialize();
        await Future<void>.delayed(const Duration(milliseconds: 200));

        expect(files.length, 2);
        expect(statuses, isNot(contains(ScanStatus.scanning)));
        await service.dispose();
      },
    );

    test(
      'getScanSignaturesPage paginates all active rows by primary key without duplicates',
      () async {
        final now = DateTime(2026, 11, 27, 12);
        for (var i = 0; i < 5; i++) {
          await dataSource.upsertImage(
            filePath: p.join(tempDir.path, 'img_$i.png'),
            fileName: 'img_$i.png',
            fileSize: 100 + i,
            createdAt: now,
            modifiedAt: now,
            metadataStatus: MetadataStatus.success,
            lastScannedAt: now,
          );
        }

        final seenIds = <int>[];
        var afterId = 0;
        while (true) {
          final page = await dataSource.getScanSignaturesPage(
            afterId: afterId,
            limit: 2,
          );
          if (page.isEmpty) break;
          for (final item in page) {
            seenIds.add(item.id);
            afterId = item.id;
          }
          if (page.length < 2) break;
        }

        expect(seenIds.length, 5);
        expect(seenIds.toSet().length, 5);
      },
    );

    test(
      'ScanStateManager counter increments suppress progress broadcast when notify is false',
      () async {
        final manager = ScanStateManager.instance;
        manager.resetSkippedCount();
        manager.resetFailedCount();
        final events = <ScanProgressInfo>[];
        final sub = manager.progressStream.listen(events.add);
        addTearDown(sub.cancel);

        manager.incrementSkippedCount(notify: false);
        manager.incrementFailedCount(notify: false);
        manager.incrementMetadataCacheCount(notify: false);
        await Future<void>.delayed(Duration.zero);

        expect(manager.skippedCount, 1);
        expect(manager.failedCount, 1);
        expect(events, isEmpty);

        manager.incrementSkippedCount(notify: true);
        await Future<void>.delayed(Duration.zero);
        expect(events.length, 1);
      },
    );

    test(
      'cleanupNestedThumbs removes nested .thumbs in background isolate without touching valid thumbs',
      () async {
        final root = Directory(p.join(tempDir.path, 'nested_thumbs_root'));
        final validThumb = File(
          p.join(root.path, '.thumbs', 'keep.png.small.thumb.jpg'),
        );
        final nestedDir = Directory(p.join(root.path, '.thumbs', '.thumbs'));
        final nestedFile = File(p.join(nestedDir.path, 'bad.thumb.jpg'));
        final original = File(p.join(root.path, 'keep.png'));

        await validThumb.parent.create(recursive: true);
        await validThumb.writeAsBytes(const [1, 2]);
        await nestedDir.create(recursive: true);
        await nestedFile.writeAsBytes(const [3, 4]);
        await original.writeAsBytes(const [5, 6]);

        final cleaned = await ThumbnailCacheService.instance
            .cleanupNestedThumbs(root.path);

        expect(cleaned, 1);
        expect(await nestedDir.exists(), isFalse);
        expect(await validThumb.exists(), isTrue);
        expect(await original.exists(), isTrue);
      },
    );
  });
}

Future<void> _deleteDirectoryWithRetry(
  Directory dir, {
  int maxAttempts = 5,
}) async {
  for (var attempt = 1; attempt <= maxAttempts; attempt++) {
    try {
      await dir.delete(recursive: true);
      return;
    } on PathAccessException {
      if (attempt == maxAttempts) return;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}
