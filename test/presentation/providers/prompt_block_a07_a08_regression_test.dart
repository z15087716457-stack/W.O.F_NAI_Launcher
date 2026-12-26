import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/prompt_block_storage.dart';
import 'package:nai_launcher/core/utils/pill_roll_engine.dart';
import 'package:nai_launcher/core/utils/prompt_block_exchange.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block_collection.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block_folder.dart';
import 'package:nai_launcher/data/repositories/prompt_block_repository.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/ui/blocks/blocks_contract.dart';
import 'package:nai_launcher/presentation/wiring/blocks_library_backend.dart';
import 'package:nai_launcher/presentation/wiring/blocks_mapping.dart';
import 'package:nai_launcher/presentation/wiring/blocks_platform.dart';
import 'package:path/path.dart' as p;

import '../../helpers/app_logger_test_isolation.dart';

class _MemorySettings extends LocalStorageService {
  final Map<String, Object?> _values = <String, Object?>{};

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      _values.containsKey(key) ? _values[key] as T? : defaultValue;

  @override
  Future<void> setSetting<T>(String key, T value) async {
    _values[key] = value;
  }

  @override
  Future<void> deleteSetting(String key) async {
    _values.remove(key);
  }
}

class _SilentBlocksPlatform extends BlocksPlatform {
  @override
  Future<void> backupDraft(String snapshot) async {}
}

void main() {
  setUpAll(AppLoggerTestIsolation.setUp);
  tearDownAll(AppLoggerTestIsolation.tearDown);

  late Directory rootDir;
  late Directory hiveDir;
  late PromptBlockStorage storage;

  Future<PromptBlockStorage> openIsolatedStorage(Directory dir) async {
    if (Hive.isBoxOpen(PromptBlockStorage.boxName)) {
      await Hive.box<String>(PromptBlockStorage.boxName).close();
    }
    Hive.init(dir.path);
    final opened = PromptBlockStorage(hivePath: dir.path);
    await opened.init();
    await opened.putMeta('fixedTagMigrationDone', '1');
    await opened.putMeta('tagLibraryMigrationDone', '1');
    await opened.putMeta('promptBlockThumbnailStorageMigratedV1', '1');
    return opened;
  }

  setUp(() async {
    rootDir = await Directory.systemTemp.createTemp('prompt_block_a07_a08_');
    hiveDir = await Directory(p.join(rootDir.path, 'hive')).create();
    storage = await openIsolatedStorage(hiveDir);
  });

  tearDown(() async {
    await storage.close();
    await Hive.close();
    if (await rootDir.exists()) {
      await rootDir.delete(recursive: true);
    }
  });

  group('A07 (#81): TXT update sync, rename safety and conflict protection', () {
    test(
      'structured chip block updated from external TXT rolls new atoms, preserves new content on title-only rename, survives reopen and leaves source TXT untouched',
      () async {
        final curationDir = await Directory(
          p.join(rootDir.path, 'curation'),
        ).create();
        final chipsTxt = File(p.join(curationDir.path, 'chips.txt'));
        await chipsTxt.writeAsString('init_a, init_b', flush: true);

        final container = ProviderContainer(
          overrides: [
            promptBlockStorageProvider.overrideWithValue(storage),
            localStorageServiceProvider.overrideWithValue(_MemorySettings()),
            blocksPlatformProvider.overrideWithValue(_SilentBlocksPlatform()),
          ],
        );
        addTearDown(container.dispose);

        await container.read(promptBlockLibraryNotifierProvider.future);
        final notifier = container.read(
          promptBlockLibraryNotifierProvider.notifier,
        );
        final backend = container.read(blocksLibraryBackendProvider);

        final initialFiles = await PromptBlockExchange.scanTxtDirectory(
          curationDir.path,
        );
        final initialPlan = PromptBlockExchange.buildPlan(
          files: initialFiles,
          library: PromptBlockLibraryData(blocks: const [], folders: const []),
          folderChainOf: (file) =>
              PromptBlockExchange.curationFolderChain(file, curationDir.path),
        );
        await notifier.applyExchangePlan(initialPlan);

        var state = await container.read(
          promptBlockLibraryNotifierProvider.future,
        );
        final imported = state.blocks.singleWhere((b) => b.title == 'chips');

        await notifier.updateBlock(
          imported.copyWith(
            atoms: const ['old_a', 'old_b', 'old_local_chip'],
            content: 'old_a, old_b, old_local_chip',
            readingTranslationZh: '旧译文',
            readingTranslationNeedsReview: false,
          ),
        );

        const updatedTxtContent = 'new_x,  new_y\nnew_z';
        await chipsTxt.writeAsString(updatedTxtContent, flush: true);
        final originalTxtBytes = await chipsTxt.readAsBytes();

        state = await container.read(promptBlockLibraryNotifierProvider.future);
        final updatedFiles = await PromptBlockExchange.scanTxtDirectory(
          curationDir.path,
        );
        final updatePlan = PromptBlockExchange.buildPlan(
          files: updatedFiles,
          library: PromptBlockLibraryData(
            blocks: state.blocks,
            folders: state.folders,
          ),
          folderChainOf: (file) =>
              PromptBlockExchange.curationFolderChain(file, curationDir.path),
        );
        expect(updatePlan.updateCount, 1);
        expect(updatePlan.localModifiedCount, 1);

        final result = await notifier.applyExchangePlan(
          updatePlan,
          updateChanged: true,
        );
        expect(result.updated, 1);

        state = await container.read(promptBlockLibraryNotifierProvider.future);
        final afterUpdate = state.blockById(imported.id)!;
        expect(afterUpdate.content, updatedTxtContent);
        expect(afterUpdate.atoms, isNull);
        expect(afterUpdate.readingTranslationNeedsReview, isTrue);

        const rollSettings = PillInstanceSettings(
          mode: PillRollMode.random,
          countMin: 2,
          countMax: 2,
          order: PillRollOrder.original,
        );
        final rolled = PillRollEngine.rollInstance(
          settings: rollSettings,
          atoms: afterUpdate.atomsOrSplit,
          rng: Random(42),
        );
        expect(rolled, contains('new_x'));
        expect(rolled, isNot(contains('old_a')));

        // 仅改标题保存不得把旧词片反写回正文，且保留原文空白/换行。
        final editDraft = BlockDraft.of(
          blockDataOf(afterUpdate, state),
        ).copyWith(title: 'chips-renamed');
        final resaved = await backend.save(editDraft, id: afterUpdate.id);
        expect(resaved.title, 'chips-renamed');
        expect(resaved.content, updatedTxtContent);
        expect(resaved.atoms, isNull);

        // 重启重读 Hive 验证落盘一致，外部 TXT 原件逐字节不变。
        await storage.close();
        storage = await openIsolatedStorage(hiveDir);
        final reloaded = await storage.getBlock(imported.id);
        expect(reloaded, isNotNull);
        expect(reloaded!.title, 'chips-renamed');
        expect(reloaded.content, updatedTxtContent);
        expect(reloaded.atoms, isNull);
        expect(reloaded.readingTranslationNeedsReview, isTrue);
        expect(await chipsTxt.readAsBytes(), originalTxtBytes);
      },
    );

    test(
      'applyExchangePlan rejects concurrent edit conflict without overwriting or creating partial records',
      () async {
        final curationDir = await Directory(
          p.join(rootDir.path, 'curation_conflict'),
        ).create();
        final fileA = File(p.join(curationDir.path, 'a.txt'));
        final fileNew = File(p.join(curationDir.path, 'sub', 'b.txt'));
        await fileA.writeAsString('v1', flush: true);

        final container = ProviderContainer(
          overrides: [
            promptBlockStorageProvider.overrideWithValue(storage),
            localStorageServiceProvider.overrideWithValue(_MemorySettings()),
          ],
        );
        addTearDown(container.dispose);

        await container.read(promptBlockLibraryNotifierProvider.future);
        final notifier = container.read(
          promptBlockLibraryNotifierProvider.notifier,
        );

        final firstPlan = PromptBlockExchange.buildPlan(
          files: await PromptBlockExchange.scanTxtDirectory(curationDir.path),
          library: PromptBlockLibraryData(blocks: const [], folders: const []),
          folderChainOf: (file) =>
              PromptBlockExchange.curationFolderChain(file, curationDir.path),
        );
        await notifier.applyExchangePlan(firstPlan);

        await fileA.writeAsString('v2_external', flush: true);
        await fileNew.parent.create(recursive: true);
        await fileNew.writeAsString('new_block', flush: true);

        final stateBeforePlan = await container.read(
          promptBlockLibraryNotifierProvider.future,
        );
        final targetBlock = stateBeforePlan.blocks.single;
        final conflictPlan = PromptBlockExchange.buildPlan(
          files: await PromptBlockExchange.scanTxtDirectory(curationDir.path),
          library: PromptBlockLibraryData(
            blocks: stateBeforePlan.blocks,
            folders: stateBeforePlan.folders,
          ),
          folderChainOf: (file) =>
              PromptBlockExchange.curationFolderChain(file, curationDir.path),
        );

        // 计划构造后、确认前用户本地修改了目标块。
        await notifier.updateBlock(
          targetBlock.copyWith(content: 'user_latest_edit'),
        );

        await expectLater(
          notifier.applyExchangePlan(conflictPlan, updateChanged: true),
          throwsStateError,
        );

        final stateAfter = await container.read(
          promptBlockLibraryNotifierProvider.future,
        );
        expect(
          stateAfter.blockById(targetBlock.id)?.content,
          'user_latest_edit',
        );
        expect(stateAfter.blocks, hasLength(1));
        expect(stateAfter.folders.any((f) => f.name == 'sub'), isFalse);
      },
    );

    test(
      'title edits and backups preserve custom and explicitly empty roll pools independently of formatting',
      () async {
        final original = PromptBlock.create(
          id: 'custom-pool',
          title: 'Custom',
          content: 'fresh_a,  fresh_b\nfresh_c',
          atoms: const ['option_a', 'option_b'],
          negativeContent: 'undesired',
          negativeAtoms: const [],
        );
        await storage.putBlock(original);
        final container = ProviderContainer(
          overrides: [
            promptBlockStorageProvider.overrideWithValue(storage),
            localStorageServiceProvider.overrideWithValue(_MemorySettings()),
            blocksPlatformProvider.overrideWithValue(_SilentBlocksPlatform()),
          ],
        );
        addTearDown(container.dispose);
        final state = await container.read(
          promptBlockLibraryNotifierProvider.future,
        );
        final loaded = state.blockById(original.id)!;
        expect(loaded.atomsOrSplit, original.atoms);
        expect(loaded.negativeAtomsOrSplit, isEmpty);
        final saved = await container
            .read(blocksLibraryBackendProvider)
            .save(
              BlockDraft.of(
                blockDataOf(loaded, state),
              ).copyWith(title: 'Renamed'),
              id: loaded.id,
            );
        final backup = await container
            .read(promptBlockLibraryNotifierProvider.notifier)
            .exportLibrary();
        final restored = PromptBlockExchange.planLibraryImport(
          json: jsonDecode(jsonEncode(backup)) as Map<String, dynamic>,
          library: PromptBlockLibraryData(blocks: const [], folders: const []),
        ).blocks.single;
        for (final b in [
          saved,
          (await storage.getBlock(original.id))!,
          restored,
        ]) {
          expect(b.content, original.content);
          expect(b.atoms, original.atoms);
          expect(b.negativeContent, original.negativeContent);
          expect(b.negativeAtoms, isEmpty);
          expect(b.negativeAtomsOrSplit, isEmpty);
          expect(b.title, 'Renamed');
        }
      },
    );
  });

  group('A08 (#82): full library backup restore with collections & safety', () {
    test(
      'roundtrips nested folders, nested collections, member order, sort order and archived blocks across isolated restart',
      () async {
        final srcContainer = ProviderContainer(
          overrides: [
            promptBlockStorageProvider.overrideWithValue(storage),
            localStorageServiceProvider.overrideWithValue(_MemorySettings()),
          ],
        );
        addTearDown(srcContainer.dispose);

        await srcContainer.read(promptBlockLibraryNotifierProvider.future);
        final srcNotifier = srcContainer.read(
          promptBlockLibraryNotifierProvider.notifier,
        );

        final rootFolder = await srcNotifier.createFolder(name: '画风根');
        final subFolder = await srcNotifier.createFolder(
          name: '二次元',
          parentId: rootFolder.id,
        );
        final b1 = await srcNotifier.createBlock(
          title: '块1',
          content: 'tag_one',
          folderId: rootFolder.id,
        );
        final b2 = await srcNotifier.createBlock(
          title: '块2',
          content: 'tag_two',
          folderId: subFolder.id,
        );
        final b3 = await srcNotifier.createBlock(
          title: '块3',
          content: 'tag_three',
        );
        final archived = await srcNotifier.createBlock(
          title: '归档块',
          content: 'archived_only',
        );
        await srcContainer
            .read(promptBlockRepositoryProvider)
            .archiveBlockForReferences(archived.id);
        await srcNotifier.refresh();

        final colRootA = await srcNotifier.createCollection(
          name: '收藏根目录A',
          isFolder: true,
        );
        final colSub = await srcNotifier.createCollection(
          name: '嵌套子目录',
          parentId: colRootA.id,
          isFolder: true,
        );
        final colRootB = await srcNotifier.createCollection(
          name: '收藏根目录B',
          isFolder: true,
        );
        final colLeaf1 = await srcNotifier.createCollection(
          name: '精选一',
          parentId: colSub.id,
        );
        final colLeaf2 = await srcNotifier.createCollection(
          name: '精选二',
          parentId: colRootA.id,
        );
        // 显式重排同级目录顺序，并按指定成员次序加入块。
        await srcNotifier.reorderCollections(null, [colRootB.id, colRootA.id]);
        await srcNotifier.toggleBlockInCollection(colLeaf1.id, b2.id);
        await srcNotifier.toggleBlockInCollection(colLeaf1.id, b1.id);
        await srcNotifier.toggleBlockInCollection(colLeaf2.id, b3.id);
        await srcNotifier.toggleBlockInCollection(colLeaf2.id, b1.id);

        final srcStateBefore = await srcContainer.read(
          promptBlockLibraryNotifierProvider.future,
        );
        final backup = await srcNotifier.exportLibrary();
        final backupSnapshot = jsonEncode(backup);

        // 导出后源库与备份文本均未被改动。
        expect(backup['schemaVersion'], 2);
        expect((backup['collections'] as List).length, 5);

        // 还原到全新隔离目标库。
        await storage.close();
        final dstHiveDir = await Directory(
          p.join(rootDir.path, 'dst_hive'),
        ).create();
        storage = await openIsolatedStorage(dstHiveDir);
        final dstContainer = ProviderContainer(
          overrides: [
            promptBlockStorageProvider.overrideWithValue(storage),
            localStorageServiceProvider.overrideWithValue(_MemorySettings()),
          ],
        );
        addTearDown(dstContainer.dispose);

        await dstContainer.read(promptBlockLibraryNotifierProvider.future);
        final dstNotifier = dstContainer.read(
          promptBlockLibraryNotifierProvider.notifier,
        );
        final summary = await dstNotifier.importLibrary(backup);
        expect(jsonEncode(backup), backupSnapshot);
        expect(summary.importedFolders, 2);
        expect(summary.importedBlocks, 4);
        expect(summary.importedCollections, 5);
        expect(summary.skippedCollections, 0);

        // 重开目标库存储验证持久化恢复完全一致。
        await storage.close();
        storage = await openIsolatedStorage(dstHiveDir);
        final reopenedContainer = ProviderContainer(
          overrides: [
            promptBlockStorageProvider.overrideWithValue(storage),
            localStorageServiceProvider.overrideWithValue(_MemorySettings()),
          ],
        );
        addTearDown(reopenedContainer.dispose);

        final restored = await reopenedContainer.read(
          promptBlockLibraryNotifierProvider.future,
        );
        expect(
          restored.folders.map((f) => (f.id, f.parentId, f.sortOrder)),
          srcStateBefore.folders.map((f) => (f.id, f.parentId, f.sortOrder)),
        );
        expect(
          restored.blocks.map((b) => b.id),
          srcStateBefore.blocks.map((b) => b.id),
        );
        expect(
          restored.archivedBlocks.map((b) => b.id),
          srcStateBefore.archivedBlocks.map((b) => b.id),
        );
        expect(
          restored.collectionTreeOrder(),
          srcStateBefore.collectionTreeOrder(),
        );
        expect(restored.collectionById(colLeaf1.id)?.blockIds, [b2.id, b1.id]);
        expect(restored.collectionById(colLeaf2.id)?.blockIds, [b3.id, b1.id]);
        expect(restored.blocksInCollectionTree(colLeaf1.id).map((b) => b.id), [
          b2.id,
          b1.id,
        ]);
        expect(restored.collectionTreeBlockCount(colRootA.id), 3);

        // 同库再次导入应全部跳过且不覆盖既有收藏集。
        final repeat = await reopenedContainer
            .read(promptBlockLibraryNotifierProvider.notifier)
            .importLibrary(backup);
        expect(repeat.importedFolders, 0);
        expect(repeat.importedBlocks, 0);
        expect(repeat.importedCollections, 0);
        expect(repeat.skippedFolders, 2);
        expect(repeat.skippedBlocks, 4);
        expect(repeat.skippedCollections, 5);
      },
    );

    test(
      'rolls back newly written folders and blocks when collection write fails, keeping existing data intact',
      () async {
        final container = ProviderContainer(
          overrides: [
            promptBlockStorageProvider.overrideWithValue(storage),
            localStorageServiceProvider.overrideWithValue(_MemorySettings()),
          ],
        );
        addTearDown(container.dispose);

        await container.read(promptBlockLibraryNotifierProvider.future);
        final notifier = container.read(
          promptBlockLibraryNotifierProvider.notifier,
        );
        final existingBlock = await notifier.createBlock(
          title: '已有块',
          content: 'keep_me',
        );
        final existingCol = await notifier.createCollection(name: '已有收藏集');

        final now = DateTime.utc(2026, 12, 25);
        final incomingBackup = <String, dynamic>{
          'schemaVersion': 2,
          'folders': [
            PromptBlockFolder.create(
              id: 'incoming-folder',
              name: '新夹',
              createdAt: now,
              updatedAt: now,
            ).toJson(),
          ],
          'blocks': [
            PromptBlock.create(
              id: 'incoming-block',
              title: '新块',
              content: 'new_one',
              folderId: 'incoming-folder',
              createdAt: now,
              updatedAt: now,
            ).toJson(),
          ],
          'collections': [
            PromptBlockCollection.create(
              // The last key violates Hive's 255-character key limit. This
              // exercises the real batch writer after both earlier valid keys.
              id: 'incoming-col'.padRight(256, 'x'),
              name: '新收藏集',
              blockIds: const ['incoming-block'],
              createdAt: now,
              updatedAt: now,
            ).toJson(),
          ],
        };

        await expectLater(
          notifier.importLibrary(incomingBackup),
          throwsA(
            isA<HiveError>().having(
              (e) => e.toString(),
              'key length',
              contains('255'),
            ),
          ),
        );

        // Reopen the physical box and verify that the batch never leaked a prefix.
        await storage.close();
        storage = await openIsolatedStorage(hiveDir);
        expect(await storage.getFolders(), isEmpty);
        expect((await storage.getBlocks()).map((b) => b.id), [
          existingBlock.id,
        ]);
        expect((await storage.getCollections()).map((c) => c.id), [
          existingCol.id,
        ]);
      },
    );
  });
}
