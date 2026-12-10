import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/storage/prompt_block_storage.dart';
import 'package:nai_launcher/core/utils/prompt_block_thumbnails.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block.dart';
import 'package:nai_launcher/data/services/prompt_block_thumbnail_migration_service.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.supportDir, this.documentsDir);
  final String supportDir;
  final String documentsDir;

  @override
  Future<String?> getApplicationSupportPath() async => supportDir;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsDir;
}

Uint8List _opaquePng(int width, int height) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(90, 140, 210, 255));
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _transparentPng(int width, int height) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(180, 60, 120, 255));
  image.setPixelRgba(0, 0, 0, 0, 0, 0);
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory sandbox;
  late Directory hiveDir;
  late Directory userDataDir;
  late Directory documentsDir;
  late PromptBlockStorage storage;

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp(
      'block_thumb_migration_test_',
    );
    hiveDir = Directory(p.join(sandbox.path, 'hive'));
    userDataDir = Directory(p.join(sandbox.path, 'app', 'user-data'));
    documentsDir = Directory(p.join(sandbox.path, 'documents'));
    await hiveDir.create(recursive: true);
    await userDataDir.create(recursive: true);
    await documentsDir.create(recursive: true);

    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths(
      userDataDir.path,
      documentsDir.path,
    );
    addTearDown(() => PathProviderPlatform.instance = previous);

    Hive.init(hiveDir.path);
    storage = PromptBlockStorage(hivePath: hiveDir.path);
    await storage.init();
    await storage.clear();
  });

  tearDown(() async {
    await storage.close();
    await Hive.close();
    if (await sandbox.exists()) {
      await sandbox.delete(recursive: true);
    }
  });

  group('PromptBlockThumbnailMigrationService', () {
    test(
      'migrates and compresses legacy cover, additional and archived thumbnails to user-data',
      () async {
        final legacyDir = await Directory(
          p.join(documentsDir.path, promptBlockThumbnailsFolderName),
        ).create(recursive: true);
        final targetDir = Directory(
          p.join(userDataDir.path, promptBlockThumbnailsFolderName),
        );
        final externalFile = File(p.join(sandbox.path, 'external.png'))
          ..writeAsBytesSync(_opaquePng(200, 200));

        final coverLegacy = File(p.join(legacyDir.path, 'cover-1.png'))
          ..writeAsBytesSync(_opaquePng(1800, 1200));
        final extraLegacy = File(p.join(legacyDir.path, 'extra-alpha.png'))
          ..writeAsBytesSync(_transparentPng(1600, 800));
        final archivedLegacy = File(p.join(legacyDir.path, 'archived-1.png'))
          ..writeAsBytesSync(_opaquePng(600, 400));

        final blockA = PromptBlock.create(
          id: 'block-a',
          title: 'Block A',
          content: '1girl',
          thumbnail: coverLegacy.path,
          thumbnailOffsetX: 0.25,
          thumbnailOffsetY: -0.4,
          thumbnailScale: 1.8,
          additionalThumbnails: [
            PromptBlockThumbnail(
              path: extraLegacy.path,
              offsetX: -0.2,
              offsetY: 0.3,
              scale: 2.1,
            ),
            PromptBlockThumbnail(path: externalFile.path),
          ],
        );
        // 共享同一张封面图的第二个块，验证去重迁移后两块同步更新。
        final blockB = PromptBlock.create(
          id: 'block-b',
          title: 'Block B',
          content: 'landscape',
          thumbnail: coverLegacy.path,
        );
        final archived = PromptBlock.create(
          id: 'block-archived',
          title: 'Archived',
          content: 'old',
          thumbnail: archivedLegacy.path,
          isArchived: true,
        );
        final missingBlock = PromptBlock.create(
          id: 'block-missing',
          title: 'Missing',
          content: 'missing',
          thumbnail: p.join(legacyDir.path, 'gone.png'),
        );

        await storage.putBlocks([blockA, blockB, archived, missingBlock]);

        final service = PromptBlockThumbnailMigrationService(
          blockStorage: storage,
          targetDirectoryProvider: () async => targetDir,
          legacyDirectoryProvider: () async => legacyDir,
        );
        await service.run();

        final migratedA = (await storage.getBlock('block-a'))!;
        final migratedB = (await storage.getBlock('block-b'))!;
        final migratedArchived = (await storage.getBlock('block-archived'))!;
        final migratedMissing = (await storage.getBlock('block-missing'))!;

        // 封面图已转存至 user-data 并压为 <=1200px JPEG，裁切参数保持不变。
        expect(
          isPathWithinDirectory(migratedA.thumbnail!, targetDir.path),
          isTrue,
        );
        expect(p.extension(migratedA.thumbnail!), '.jpg');
        expect(migratedA.thumbnailOffsetX, 0.25);
        expect(migratedA.thumbnailOffsetY, -0.4);
        expect(migratedA.thumbnailScale, 1.8);
        final decodedCover = img.decodeJpg(
          await File(migratedA.thumbnail!).readAsBytes(),
        );
        expect(decodedCover, isNotNull);
        expect(decodedCover!.width, 1200);
        expect(decodedCover.height, 800);

        // 共享缩略图的第二个块指向同一个目标文件。
        expect(migratedB.thumbnail, migratedA.thumbnail);

        // 附加透明图保留 PNG 与透明通道并缩放。
        final migratedExtra = migratedA.additionalThumbnails.first;
        expect(
          isPathWithinDirectory(migratedExtra.path, targetDir.path),
          isTrue,
        );
        expect(p.extension(migratedExtra.path), '.png');
        expect(migratedExtra.offsetX, -0.2);
        expect(migratedExtra.offsetY, 0.3);
        expect(migratedExtra.scale, 2.1);
        final decodedExtra = img.decodePng(
          await File(migratedExtra.path).readAsBytes(),
        );
        expect(decodedExtra, isNotNull);
        expect(decodedExtra!.width, 1200);
        expect(decodedExtra.height, 600);
        expect(decodedExtra.hasAlpha, isTrue);

        // 托管目录外的外部文件原样不动。
        expect(migratedA.additionalThumbnails[1].path, externalFile.path);
        expect(await externalFile.exists(), isTrue);

        // 归档块同步迁移。
        expect(
          isPathWithinDirectory(migratedArchived.thumbnail!, targetDir.path),
          isTrue,
        );
        expect(await File(migratedArchived.thumbnail!).exists(), isTrue);

        // 原先就缺失的文件不阻塞迁移完成。
        expect(migratedMissing.thumbnail, p.join(legacyDir.path, 'gone.png'));

        // 旧 Documents 副本和空目录已清理，且写前备份快照存在。
        expect(await coverLegacy.exists(), isFalse);
        expect(await extraLegacy.exists(), isFalse);
        expect(await archivedLegacy.exists(), isFalse);
        expect(await legacyDir.exists(), isFalse);

        final backupFile = File(
          p.join(
            userDataDir.path,
            'hive',
            'backup_before_thumbnail_migration',
            'blocks_before_thumbnail_migration.json',
          ),
        );
        expect(await backupFile.exists(), isTrue);
        final backupJson =
            jsonDecode(await backupFile.readAsString()) as Map<String, dynamic>;
        expect(backupJson['blockCount'], 4);

        // 元数据旗标已落盘。
        expect(
          await storage.getMeta(
            PromptBlockThumbnailMigrationService.doneMetaKey,
          ),
          '1',
        );
        expect(
          await storage.getMeta(
            PromptBlockThumbnailMigrationService.managedDirMetaKey,
          ),
          p.normalize(targetDir.path),
        );
      },
    );

    test(
      'automatically relinks thumbnails after launcher folder relocation',
      () async {
        final oldUserData = Directory(
          p.join(sandbox.path, 'old-app', 'user-data'),
        );
        final oldThumbDir = await Directory(
          p.join(oldUserData.path, promptBlockThumbnailsFolderName),
        ).create(recursive: true);

        final savedPath = await savePromptBlockThumbnailToDirectory(
          _opaquePng(400, 300),
          oldThumbDir,
          fileStem: 'portable-1',
        );
        final originalBytes = await File(savedPath).readAsBytes();

        final block = PromptBlock.create(
          id: 'relocate-1',
          title: 'Relocate',
          content: 'test',
          thumbnail: savedPath,
        );
        await storage.putBlock(block);
        await storage.putMeta(
          PromptBlockThumbnailMigrationService.doneMetaKey,
          '1',
        );
        await storage.putMeta(
          PromptBlockThumbnailMigrationService.managedDirMetaKey,
          p.normalize(oldThumbDir.path),
        );

        // 模拟用户把整个启动器文件夹移动到新位置。
        final newUserData = Directory(
          p.join(sandbox.path, 'moved-app', 'user-data'),
        );
        await newUserData.create(recursive: true);
        final newThumbDir = Directory(
          p.join(newUserData.path, promptBlockThumbnailsFolderName),
        );
        await oldThumbDir.rename(newThumbDir.path);

        final service = PromptBlockThumbnailMigrationService(
          blockStorage: storage,
          targetDirectoryProvider: () async => newThumbDir,
          legacyDirectoryProvider: () async => null,
        );
        await service.run();

        final relinked = (await storage.getBlock('relocate-1'))!;
        expect(
          relinked.thumbnail,
          p.join(newThumbDir.path, p.basename(savedPath)),
        );
        // 仅重绑路径，不重新编码。
        expect(await File(relinked.thumbnail!).readAsBytes(), originalBytes);
        expect(
          await storage.getMeta(
            PromptBlockThumbnailMigrationService.managedDirMetaKey,
          ),
          p.normalize(newThumbDir.path),
        );
      },
    );

    test(
      'deletePromptBlockThumbnail removes managed files in both current and legacy dirs only',
      () async {
        final currentDir = await promptBlockThumbnailDirectory();
        final legacyDir = await legacyPromptBlockThumbnailDirectory();
        await currentDir.create(recursive: true);
        await legacyDir.create(recursive: true);

        final currentFile = File(p.join(currentDir.path, 'a.jpg'))
          ..writeAsBytesSync([1, 2, 3]);
        final legacyFile = File(p.join(legacyDir.path, 'b.png'))
          ..writeAsBytesSync([4, 5, 6]);
        final outsideFile = File(p.join(sandbox.path, 'keep.png'))
          ..writeAsBytesSync([7, 8, 9]);

        await deletePromptBlockThumbnail(currentFile.path);
        await deletePromptBlockThumbnail(legacyFile.path);
        await deletePromptBlockThumbnail(outsideFile.path);

        expect(await currentFile.exists(), isFalse);
        expect(await legacyFile.exists(), isFalse);
        expect(await outsideFile.exists(), isTrue);
      },
    );
  });
}
