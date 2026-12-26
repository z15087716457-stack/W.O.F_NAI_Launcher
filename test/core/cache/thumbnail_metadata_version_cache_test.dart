import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'package:nai_launcher/core/cache/thumbnail_cache_service.dart';
import 'package:nai_launcher/data/services/image_metadata_service.dart';
import 'package:nai_launcher/data/services/metadata/cache_manager.dart';
import 'package:nai_launcher/data/services/metadata/hash_calculator.dart';
import 'package:nai_launcher/data/services/metadata/isolate_metadata_service.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';

Uint8List _solidPng(int width, int height, int r, int g, int b) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  return Uint8List.fromList(img.encodePng(image));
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

void main() {
  test(
    'C21: thumbnail disk and memory cache invalidate when overwritten with older mtime',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('nai_wave3_thumb_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final target = File(p.join(tempDir.path, 'cover.png'));
      final newerTime = DateTime.utc(2026, 9, 10, 12);
      final olderTime = DateTime.utc(2026, 9, 1, 12);

      await target.writeAsBytes(_solidPng(64, 64, 230, 20, 20));
      target.setLastModifiedSync(newerTime);

      final service = ThumbnailCacheService.instance;
      await service.init();
      final firstThumb = await service.generateThumbnail(
        target.path,
        size: ThumbnailSize.small,
      );
      expect(firstThumb, isNotNull);
      expect(
        service.peekVerifiedThumbnailPath(
          target.path,
          size: ThumbnailSize.small,
          originalModifiedAt: newerTime,
          originalSize: target.lengthSync(),
        ),
        firstThumb,
      );

      // 同路径覆盖为蓝图并回拨修改时间
      await target.writeAsBytes(_solidPng(72, 72, 20, 40, 235));
      target.setLastModifiedSync(olderTime);

      expect(
        service.peekVerifiedThumbnailPath(
          target.path,
          size: ThumbnailSize.small,
          originalModifiedAt: olderTime,
          originalSize: target.lengthSync(),
        ),
        isNull,
      );
      expect(
        await service.getThumbnailPath(target.path, size: ThumbnailSize.small),
        isNull,
      );

      final rebuilt = await service.generateThumbnail(
        target.path,
        size: ThumbnailSize.small,
      );
      expect(rebuilt, isNotNull);
      final decoded = img.decodeJpg(await File(rebuilt!).readAsBytes());
      expect(decoded, isNotNull);
      final pixel = decoded!.getPixel(decoded.width ~/ 2, decoded.height ~/ 2);
      expect(pixel.b, greaterThan(pixel.r));
    },
  );

  test(
    'C21: legacy untagged v2 thumbnails remain readable for prewarm while corrupt WOFV1 markers invalidate',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'nai_wave3_thumb_legacy_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final service = ThumbnailCacheService.instance;
      await service.init();
      final thumbsDir = Directory(
        p.join(
          tempDir.path,
          ThumbnailCacheService.thumbsDirName,
          ThumbnailCacheService.cacheVersionDirName,
        ),
      )..createSync(recursive: true);
      final jpeg = Uint8List.fromList(
        img.encodeJpg(img.Image(width: 64, height: 48)),
      );
      final baseTime = DateTime.utc(2026, 12, 20, 12);

      // 1) 无 WOFV1 标记的旧版 v2 缓存：原图时间不晚于缓存时间时应命中并写入内存热点缓存
      final legacyOriginal = File(p.join(tempDir.path, 'legacy.png'))
        ..writeAsBytesSync(_solidPng(64, 48, 80, 160, 220))
        ..setLastModifiedSync(baseTime);
      final legacyThumb =
          File(
              p.join(
                thumbsDir.path,
                ThumbnailCacheService.buildThumbnailFileNameForTest(
                  legacyOriginal.path,
                  size: ThumbnailSize.large,
                ),
              ),
            )
            ..writeAsBytesSync(jpeg)
            ..setLastModifiedSync(baseTime.add(const Duration(seconds: 30)));

      expect(
        await service.getThumbnailPath(
          legacyOriginal.path,
          size: ThumbnailSize.large,
        ),
        legacyThumb.path,
      );
      expect(
        service.peekVerifiedThumbnailPath(
          legacyOriginal.path,
          size: ThumbnailSize.large,
          originalModifiedAt: baseTime,
          originalSize: legacyOriginal.lengthSync(),
        ),
        legacyThumb.path,
      );

      // 原图修改时间晚于旧版缓存时必须失效
      legacyOriginal.setLastModifiedSync(
        baseTime.add(const Duration(minutes: 2)),
      );
      expect(
        await service.getThumbnailPath(
          legacyOriginal.path,
          size: ThumbnailSize.large,
        ),
        isNull,
      );

      // 2) 截断/损坏的 WOFV1 标记不得回落旧 mtime 规则，必须失效
      final corruptOriginal = File(p.join(tempDir.path, 'corrupt.png'))
        ..writeAsBytesSync(_solidPng(64, 48, 90, 90, 90))
        ..setLastModifiedSync(baseTime);
      final truncatedPayload = utf8.encode('WOFV1:123');
      final corruptJpeg = Uint8List.fromList([
        0xFF,
        0xD8,
        0xFF,
        0xFE,
        0x00,
        0x40, // 故意虚高段长模拟截断
        ...truncatedPayload,
      ]);
      File(
          p.join(
            thumbsDir.path,
            ThumbnailCacheService.buildThumbnailFileNameForTest(
              corruptOriginal.path,
              size: ThumbnailSize.large,
            ),
          ),
        )
        ..writeAsBytesSync(corruptJpeg)
        ..setLastModifiedSync(baseTime.add(const Duration(seconds: 30)));

      expect(
        await service.getThumbnailPath(
          corruptOriginal.path,
          size: ThumbnailSize.large,
        ),
        isNull,
      );
    },
  );

  test(
    'C22: ImageMetadataService invalidates stale path hash after same-path overwrite',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('nai_wave3_meta_');
      addTearDown(() async {
        IsolateMetadataService.instance.dispose();
        await Hive.close();
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      Hive.init(p.join(tempDir.path, 'hive'));
      await MetadataCacheManager().initialize();
      await IsolateMetadataService.instance.initialize();

      final target = File(p.join(tempDir.path, 'sample.png'));
      final v1Bytes = await UnifiedMetadataParser.embedMetadata(
        _solidPng(32, 32, 200, 10, 10),
        jsonEncode({'prompt': 'old v1 prompt', 'seed': 3101}),
      );
      final v2Bytes = await UnifiedMetadataParser.embedMetadata(
        _solidPng(40, 40, 10, 20, 220),
        jsonEncode({'prompt': 'new v2 overwritten prompt', 'seed': 3202}),
      );
      await target.writeAsBytes(v1Bytes);

      final service = ImageMetadataService();
      service.resetStatistics();
      final meta1 = await service.getMetadataImmediate(target.path);
      expect(meta1?.prompt, 'old v1 prompt');
      expect(meta1?.seed, 3101);

      // 真实缓存命中：同一文件未修改时再次读取应直接命中缓存
      final hitsBefore = service.parseStatistics.cacheHitCount;
      final meta1Cached = await service.getMetadataImmediate(target.path);
      expect(meta1Cached?.prompt, 'old v1 prompt');
      expect(meta1Cached?.seed, 3101);
      expect(service.parseStatistics.cacheHitCount, hitsBefore + 1);

      // 原地覆盖且故意用等价路径变体调用 invalidatePath
      await target.writeAsBytes(v2Bytes);
      service.invalidatePath(_windowsVariant(target.path));

      final meta2 = await service.getMetadataImmediate(target.path);
      expect(meta2?.prompt, 'new v2 overwritten prompt');
      expect(meta2?.seed, 3202);
    },
  );

  test(
    'C22: FileHashCalculator normalizes Windows keys, guards concurrent invalidation, and prunes old buckets',
    () async {
      final calc = FileHashCalculator()..clearCache();
      final tempDir = await Directory.systemTemp.createTemp('nai_wave3_hash_');
      addTearDown(() async {
        calc.clearCache();
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final file = File(p.join(tempDir.path, 'item.png'));
      final v1Bytes = _solidPng(16, 16, 10, 20, 30);
      final v2Bytes = _solidPng(20, 20, 200, 10, 10);
      await file.writeAsBytes(v1Bytes);

      final v1Hash = calc.calculateFromBytes(v1Bytes);
      final v2Hash = calc.calculateFromBytes(v2Bytes);

      // 并发计算期间触发失效：旧代际令牌不得回写覆盖新哈希
      final staleToken = calc.versionTokenFor(file.path);
      calc.invalidatePath(_windowsVariant(file.path));
      expect(
        calc.registerComputedHashIfCurrent(
          file.path,
          v1Hash,
          clearGeneration: staleToken.clear,
          pathGeneration: staleToken.path,
        ),
        isFalse,
      );
      expect(calc.getHashForPath(file.path), isNull);

      // 写入新哈希后，旧哈希桶必须同步清理
      calc.registerPathHash(file.path, v1Hash);
      calc.registerPathHash(_windowsVariant(file.path), v2Hash);
      if (Platform.isWindows) {
        expect(calc.getHashForPath(file.path), v2Hash);
        expect(calc.getPathsForHash(v1Hash), isEmpty);
        expect(calc.getPathsForHash(v2Hash), hasLength(1));
      } else {
        // 大小写敏感平台不得误合并不同大小写路径
        expect(calc.getHashForPath(file.path), v1Hash);
        expect(calc.getPathsForHash(v1Hash), [file.path]);
      }

      // 失效后再次计算得到最新磁盘内容哈希
      await file.writeAsBytes(v2Bytes);
      calc.invalidatePath(_windowsVariant(file.path));
      expect(await calc.calculate(file.path), v2Hash);
      expect(calc.lookupCachedHash(_windowsVariant(file.path)), v2Hash);

      // Windows 仅大小写重命名时保留哈希并更新展示路径
      if (Platform.isWindows) {
        final renamedVariant = _windowsVariant(file.path);
        calc.notifyPathChanged(file.path, renamedVariant);
        expect(calc.getHashForPath(file.path), v2Hash);
        expect(calc.getPathsForHash(v2Hash), [renamedVariant]);
      }
    },
  );
}
