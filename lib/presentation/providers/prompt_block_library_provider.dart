import 'package:collection/collection.dart';
import 'dart:io';
import 'package:hive/hive.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../core/storage/local_storage_service.dart';
import '../../core/storage/prompt_block_storage.dart';
import '../../core/utils/prompt_block_exchange.dart';
import '../../core/utils/prompt_block_thumbnails.dart';
import '../../data/models/prompt_block/prompt_block.dart';
import '../../data/models/prompt_block/prompt_block_collection.dart';
import '../../data/models/prompt_block/prompt_block_folder.dart';
import '../../data/repositories/prompt_block_repository.dart';
import '../../data/services/fixed_tag_migration_service.dart';
import '../../data/services/prompt_block_thumbnail_migration_service.dart';
import '../../data/services/tag_library_migration_service.dart';
import '../../core/utils/localization_extension.dart';

part 'prompt_block_library_provider.g.dart';

enum PromptBlockTransferKind { folder, favorites, collection }

class PromptBlockTransferTarget {
  const PromptBlockTransferTarget(this.kind, [this.id]);
  final PromptBlockTransferKind kind;
  final String? id;
}

enum PromptBlockTransferMode { copy, move }

/// 块库页面和后续 Prompt 工作区共用的只读状态快照。
class PromptBlockLibraryState {
  PromptBlockLibraryState({
    required List<PromptBlock> blocks,
    required List<PromptBlockFolder> folders,
    List<PromptBlockCollection>? collections,
    List<PromptBlock> archivedBlocks = const [],
  }) : blocks = List.unmodifiable(blocks.where((block) => !block.isArchived)),
       archivedBlocks = List.unmodifiable([
         ...blocks.where((block) => block.isArchived),
         ...archivedBlocks,
       ]),
       folders = List.unmodifiable(folders),
       collections = List.unmodifiable(collections ?? const []);

  final List<PromptBlock> blocks;
  final List<PromptBlock> archivedBlocks;
  final List<PromptBlockFolder> folders;

  /// 收藏集树（收藏集 + 收藏文件夹混合，parentId 挂接成树）。
  final List<PromptBlockCollection> collections;

  /// 获取指定文件夹内的直属块。
  List<PromptBlock> blocksInFolder(String? folderId) =>
      blocks.childrenOf(folderId);

  /// 获取指定文件夹子树内的全部块（直属 + 各级后代文件夹）。
  ///
  /// 按文件夹树顺序排列：每个文件夹先列直属块，再按用户排序逐个下钻
  /// 子文件夹，让点选父文件夹时能完整浏览整棵子树的内容。
  List<PromptBlock> blocksInFolderTree(String? folderId) {
    final result = <PromptBlock>[];

    void visit(String? id) {
      result.addAll(blocks.childrenOf(id));
      for (final folder in folders.childrenOf(id)) {
        visit(folder.id);
      }
    }

    visit(folderId);
    return result;
  }

  /// 全库文件夹树序映射（根目录为 0，之后按 DFS：先同级文件夹用户排序，
  /// 再逐层下钻），供排序回退使用；不在映射里的文件夹 ID 视为排在最后。
  Map<String?, int> folderTreeOrder() {
    final order = <String?, int>{};
    var next = 0;

    void visit(String? id) {
      order[id] = next++;
      for (final folder in folders.childrenOf(id)) {
        visit(folder.id);
      }
    }

    visit(null);
    return order;
  }

  /// 获取已收藏的块。
  List<PromptBlock> get favoriteBlocks =>
      blocks.where((block) => block.isFavorite).toList();

  /// 获取指定父文件夹的直属子文件夹。
  List<PromptBlockFolder> foldersIn(String? parentId) =>
      folders.childrenOf(parentId);

  /// 获取指定父级（null=收藏区根级）的直属收藏节点。
  List<PromptBlockCollection> collectionsIn(String? parentId) =>
      collections.childrenOf(parentId);

  PromptBlockCollection? collectionById(String id) {
    for (final node in collections) {
      if (node.id == id) return node;
    }
    return null;
  }

  /// 块当前所在的收藏集 ID 集合（不含收藏文件夹）。
  Set<String> collectionIdsOfBlock(String blockId) {
    return {
      for (final node in collections)
        if (!node.isFolder && node.blockIds.contains(blockId)) node.id,
    };
  }

  /// 收藏节点的可见块：收藏集 = 成员列表序（过滤已删除块）；
  /// 收藏文件夹 = 子树内全部收藏集成员的并集（按库内文件夹序排列）。
  List<PromptBlock> blocksInCollectionTree(String nodeId) {
    final node = collectionById(nodeId);
    if (node == null) return const [];
    if (!node.isFolder) {
      final byId = {for (final block in blocks) block.id: block};
      return [
        for (final blockId in node.blockIds)
          if (byId[blockId] case final block?) block,
      ];
    }
    final memberIds = <String>{};
    final subtreeIds = <String>{
      nodeId,
      ...collections.getDescendantIds(nodeId),
    };
    for (final child in collections) {
      if (child.isFolder || !subtreeIds.contains(child.id)) continue;
      memberIds.addAll(child.blockIds);
    }
    return blocks.where((block) => memberIds.contains(block.id)).toList();
  }

  /// 收藏文件夹的子树成员数（子孙收藏集成员的并集去重），供侧栏计数。
  int collectionTreeBlockCount(String nodeId) {
    return blocksInCollectionTree(nodeId).length;
  }

  /// 收藏集树的 DFS 顺序 id 列表（同级按用户排序，逐层下钻），
  /// 供扁平化展示（窄布局下拉框等）使用。
  List<String> collectionTreeOrder() {
    final order = <String>[];

    void visit(String? parentId) {
      for (final node in collections.childrenOf(parentId)) {
        order.add(node.id);
        visit(node.id);
      }
    }

    visit(null);
    return order;
  }

  /// 文件夹的根→当前路径名（`A / B / C`），用于分段标题与扁平展示。
  String folderPath(String folderId) {
    try {
      return folders.getPath(folderId).map((folder) => folder.name).join(' / ');
    } on Object {
      return folderId;
    }
  }

  /// 收藏节点的根→节点路径名（`A / B / C`），用于扁平展示。
  String collectionPath(String nodeId) {
    try {
      return collections.getPath(nodeId).map((node) => node.name).join(' / ');
    } on Object {
      return nodeId;
    }
  }

  PromptBlock? blockById(String id) {
    for (final block in blocks) {
      if (block.id == id) return block;
    }
    for (final block in archivedBlocks) {
      if (block.id == id) return block;
    }
    return null;
  }

  PromptBlockFolder? folderById(String id) {
    for (final folder in folders) {
      if (folder.id == id) return folder;
    }
    return null;
  }
}

final promptBlockStorageProvider = Provider<PromptBlockStorage>(
  (ref) => PromptBlockStorage(),
);

final promptBlockRepositoryProvider = Provider<PromptBlockRepository>(
  (ref) => PromptBlockRepository(ref.watch(promptBlockStorageProvider)),
);

/// 全局 Prompt 块库状态管理。
@Riverpod(keepAlive: true)
class PromptBlockLibraryNotifier extends _$PromptBlockLibraryNotifier {
  @override
  Future<PromptBlockLibraryState> build() async {
    // 旧固定词 → 块库/颜料版的一次性迁移（幂等，meta 旗标短路）。
    await FixedTagMigrationService(
      blockStorage: ref.watch(promptBlockStorageProvider),
      localStorage: ref.watch(localStorageServiceProvider),
    ).run();
    // 旧本地词库 → 块库的一次性迁移（复制不搬移；退役确认后旧键才清理）。
    await TagLibraryMigrationService(
      blockStorage: ref.watch(promptBlockStorageProvider),
      localStorage: ref.watch(localStorageServiceProvider),
    ).run();
    // 块预览图从 Documents 压缩迁移至启动器 user-data（幂等；整包挪盘时自动重绑）。
    await PromptBlockThumbnailMigrationService(
      blockStorage: ref.watch(promptBlockStorageProvider),
    ).run();
    final data = await ref.watch(promptBlockRepositoryProvider).load();
    return PromptBlockLibraryState(
      blocks: data.blocks,
      folders: data.folders,
      collections: data.collections,
    );
  }

  /// 重新从 Hive 读取块库。
  Future<void> refresh({bool preserveCurrent = false}) async {
    final repository = ref.read(promptBlockRepositoryProvider);
    if (!preserveCurrent) state = const AsyncLoading();
    try {
      state = AsyncData(_toState(await repository.load()));
    } catch (error, stackTrace) {
      state = AsyncError(error, stackTrace);
      rethrow;
    }
  }

  Future<PromptBlock> createBlock({
    required String title,
    required String content,
    String? folderId,
    String color = '#FF607D8B',
    String appearance = 'classic',
    String? readingTranslationZh,
    List<Map<String, dynamic>>? readingTranslationMarks,
    bool readingTranslationNeedsReview = false,
    String readingTranslationLanguageCode = 'zh',
    bool readingTranslationEdited = false,
    String? iconName,
    String? thumbnail,
    double thumbnailOffsetX = 0.0,
    double thumbnailOffsetY = 0.0,
    double thumbnailScale = 1.0,
    List<PromptBlockThumbnail> additionalThumbnails = const [],
    int? sortOrder,
    List<String>? atoms,
    String negativeContent = '',
    List<String>? negativeAtoms,
    PromptBlockGenerationSettings? generationSettings,
    List<PromptBlockTag> tags = const [],
    bool isFavorite = false,
    void Function()? beforeWrite,
  }) {
    return _mutate(
      (repository) => repository.createBlock(
        title: title,
        content: content,
        readingTranslationZh: readingTranslationZh,
        readingTranslationMarks: readingTranslationMarks,
        readingTranslationNeedsReview: readingTranslationNeedsReview,
        readingTranslationLanguageCode: readingTranslationLanguageCode,
        readingTranslationEdited: readingTranslationEdited,
        folderId: folderId,
        atoms: atoms,
        negativeContent: negativeContent,
        negativeAtoms: negativeAtoms,
        generationSettings: generationSettings,
        tags: tags,
        isFavorite: isFavorite,
        color: color,
        appearance: appearance,
        iconName: iconName,
        thumbnail: thumbnail,
        thumbnailOffsetX: thumbnailOffsetX,
        thumbnailOffsetY: thumbnailOffsetY,
        thumbnailScale: thumbnailScale,
        additionalThumbnails: additionalThumbnails,
        sortOrder: sortOrder,
        beforeWrite: beforeWrite,
      ),
    );
  }

  Future<PromptBlock> updateBlock(PromptBlock block) =>
      _mutate((repository) => repository.updateBlock(block));

  Future<PromptBlock> updateBlockIfUnchanged(
    PromptBlock expected,
    PromptBlock block,
  ) => _mutate((repository) async {
    final current = await repository.getBlock(block.id);
    if (current == null ||
        current.copyWith(
              useCount: expected.useCount,
              updatedAt: expected.updatedAt,
            ) !=
            expected) {
      throw StateError(currentL10n.bridge_conflict);
    }
    return repository.updateBlock(block.copyWith(useCount: current.useCount));
  });

  Future<PromptBlock> setBlockFavorite(String id, bool value) =>
      _mutate((repository) async {
        final current = await repository.getBlock(id);
        if (current == null) {
          throw StateError(currentL10n.styleExplore_operationFailed);
        }
        return current.isFavorite == value
            ? current
            : repository.toggleFavorite(id);
      });

  /// 使用次数 +1：块被插入提示词（点击/拖拽同一汇点）时调用。
  ///
  /// 轻量路径——只回写单条块记录、原位替换 state 中该条，不走整库
  /// reload，避免每次插入都触发块库面板重建；失败静默，不阻断插入。
  Future<void> incrementUseCount(String blockId) async {
    // 块库 Box 未初始化（纯内存测试等）时直接短路：不触发 lazy 初始化，
    // 也就不会产生存储层异常。
    if (!Hive.isBoxOpen(PromptBlockStorage.boxName)) return;
    try {
      final repository = ref.read(promptBlockRepositoryProvider);
      final updated = await repository.incrementUseCount(blockId);
      if (updated == null) return;
      final current = state.valueOrNull;
      if (current == null) return;
      state = AsyncData(
        PromptBlockLibraryState(
          blocks: [
            for (final block in current.blocks)
              block.id == blockId
                  ? block.copyWith(
                      useCount: block.useCount > updated.useCount
                          ? block.useCount
                          : updated.useCount,
                    )
                  : block,
          ],
          archivedBlocks: [
            for (final block in current.archivedBlocks)
              block.id == blockId
                  ? block.copyWith(
                      useCount: block.useCount > updated.useCount
                          ? block.useCount
                          : updated.useCount,
                    )
                  : block,
          ],
          folders: current.folders,
          collections: current.collections,
        ),
      );
    } catch (_) {
      // 统计失败不阻断主流程
    }
  }

  Future<PromptBlock> toggleFavorite(String blockId) =>
      _mutate((repository) => repository.toggleFavorite(blockId));

  Future<PromptBlock> moveBlock(String blockId, String? folderId) =>
      _mutate((repository) => repository.moveBlock(blockId, folderId));

  Future<void> deleteBlock(String blockId) async {
    final thumbnails =
        state.valueOrNull?.blockById(blockId)?.thumbnails ??
        const <PromptBlockThumbnail>[];
    await _mutate((repository) => repository.deleteBlock(blockId));
    await _discardThumbnails(thumbnails.map((image) => image.path));
  }

  Future<void> _discardThumbnails(Iterable<String> paths) async {
    final candidates = paths.toSet();
    if (candidates.isEmpty) return;
    final used = {
      for (final block
          in await ref.read(promptBlockStorageProvider).getBlocks())
        for (final image in block.thumbnails) image.path,
    };
    for (final path in candidates.difference(used)) {
      await deletePromptBlockThumbnail(path);
    }
  }

  /// 批量删除块：循环单块删除，末尾单次整库 reload（不走 N 次 [_mutate]）。
  /// 任一块失败即中断并进入 AsyncError，reload 后状态以落盘为准。
  /// 成功删除的块其缩略图文件一并回收。
  Future<void> deleteBlocks(List<String> blockIds) async {
    if (blockIds.isEmpty) return;
    final repository = ref.read(promptBlockRepositoryProvider);
    final thumbnails = {
      for (final id in blockIds)
        for (final image
            in state.valueOrNull?.blockById(id)?.thumbnails ??
                const <PromptBlockThumbnail>[])
          image.path,
    };
    try {
      for (final blockId in blockIds) {
        await repository.deleteBlock(blockId);
      }
      state = AsyncData(_toState(await repository.load()));
    } catch (error, stackTrace) {
      state = AsyncError(error, stackTrace);
      rethrow;
    }
    await _discardThumbnails(thumbnails);
  }

  /// 批量移动块到目标文件夹（null = 根目录），末尾单次整库 reload。
  Future<void> moveBlocks(List<String> blockIds, String? folderId) async {
    if (blockIds.isEmpty) return;
    final repository = ref.read(promptBlockRepositoryProvider);
    try {
      for (final blockId in blockIds) {
        await repository.moveBlock(blockId, folderId);
      }
      state = AsyncData(_toState(await repository.load()));
    } catch (error, stackTrace) {
      state = AsyncError(error, stackTrace);
      rethrow;
    }
  }

  /// 批量设置收藏状态：只对当前态与目标不一致的块调用 toggle，末尾单次 reload。
  Future<void> setFavorite(List<String> blockIds, bool favorite) async {
    if (blockIds.isEmpty) return;
    final current = state.valueOrNull;
    final toToggle = <String>[];
    for (final blockId in blockIds) {
      final block = current?.blockById(blockId);
      if (block != null && block.isFavorite != favorite) toToggle.add(blockId);
    }
    if (toToggle.isEmpty) return;
    final repository = ref.read(promptBlockRepositoryProvider);
    try {
      for (final blockId in toToggle) {
        await repository.toggleFavorite(blockId);
      }
      state = AsyncData(_toState(await repository.load()));
    } catch (error, stackTrace) {
      state = AsyncError(error, stackTrace);
      rethrow;
    }
  }

  /// 目标中同源实体的数量。替换前由界面明确征求确认。
  int transferConflictCount(
    List<String> ids,
    PromptBlockTransferTarget target,
  ) => transferConflictIds(ids, target).length;

  /// 目标中会被同源替换的目标块 ID 集合，供确认前后核对冲突未变化。
  Set<String> transferConflictIds(
    List<String> ids,
    PromptBlockTransferTarget target,
  ) {
    final current = state.valueOrNull;
    if (current == null) return const {};
    final destination = _blocksInTransferTarget(current, target);
    final result = <String>{};
    for (final id in ids) {
      final source = current.blockById(id);
      if (source == null) continue;
      for (final item in destination) {
        if (item.id != source.id && item.lineageKey == source.lineageKey) {
          result.add(item.id);
          break;
        }
      }
    }
    return result;
  }

  List<PromptBlock> _blocksInTransferTarget(
    PromptBlockLibraryState current,
    PromptBlockTransferTarget target,
  ) => switch (target.kind) {
    PromptBlockTransferKind.folder =>
      current.blocks.where((block) => block.folderId == target.id).toList(),
    PromptBlockTransferKind.favorites => current.favoriteBlocks,
    PromptBlockTransferKind.collection =>
      current.blocks
          .where(
            (block) =>
                current
                    .collectionById(target.id ?? '')
                    ?.blockIds
                    .contains(block.id) ??
                false,
          )
          .toList(),
  };

  /// 复制创建独立实体；移动保留原 ID。替换保留目标 ID，使目标已有引用稳定。
  Future<void> transferBlocks(
    List<String> ids,
    PromptBlockTransferTarget target,
    PromptBlockTransferMode mode, {
    String? sourceCollectionId,
    bool sourceFavorites = false,
    bool replaceConflicts = false,
  }) async {
    if (ids.isEmpty) return;
    final repository = ref.read(promptBlockRepositoryProvider);
    final current = _toState(await repository.load());
    final destination = _blocksInTransferTarget(current, target);
    final sources = [
      for (final id in ids)
        if (current.blockById(id) case final block?) block,
    ];
    if (sources.length != ids.toSet().length) {
      throw StateError(currentL10n.blockLibrary_changedSelectAgain);
    }
    if (sources.any((block) => block.isArchived)) {
      throw StateError(currentL10n.blockLibrary_hiddenSource);
    }
    if (sources.map((block) => block.lineageKey).toSet().length !=
        sources.length) {
      throw StateError(currentL10n.blockLibrary_sameSourceSelected);
    }
    final conflicts = <String, PromptBlock>{};
    for (final source in sources) {
      for (final item in destination) {
        if (item.id != source.id && item.lineageKey == source.lineageKey) {
          conflicts[source.id] = item;
          break;
        }
      }
    }
    if (conflicts.isNotEmpty && !replaceConflicts) {
      throw StateError(currentL10n.blockLibrary_sameSourceExists);
    }
    final createdThumbnails = <String>[];
    final oldThumbnails = <String>[];
    try {
      for (final source in sources) {
        final existing = conflicts[source.id];
        // 原地复制不新增同源重影；原地移动仍需清理来源的其他分类关系。
        if (mode == PromptBlockTransferMode.copy &&
            destination.any((item) => item.id == source.id)) {
          continue;
        }
        PromptBlock placed;
        if (existing != null || mode == PromptBlockTransferMode.copy) {
          final copiedImages = <PromptBlockThumbnail>[];
          for (final image in source.thumbnails) {
            final file = File(image.path);
            if (await file.exists()) {
              final imagePath = await savePromptBlockThumbnail(
                await file.readAsBytes(),
              );
              createdThumbnails.add(imagePath);
              copiedImages.add(image.copyWith(path: imagePath));
            }
          }
          if (existing != null) {
            oldThumbnails.addAll(
              existing.thumbnails.map((image) => image.path),
            );
            placed = await repository.updateBlock(
              source
                  .withThumbnails(copiedImages)
                  .copyWith(
                    id: existing.id,
                    lineageId: source.lineageKey,
                    folderId: existing.folderId,
                    sortOrder: existing.sortOrder,
                    isFavorite: existing.isFavorite,
                    isArchived: false,
                    createdAt: existing.createdAt,
                    useCount: existing.useCount,
                    sourcePath: null,
                    sourceHash: null,
                    importedAt: null,
                  ),
            );
          } else {
            placed = source
                .withThumbnails(copiedImages)
                .copyWith(
                  id: const Uuid().v4(),
                  lineageId: source.lineageKey,
                  folderId: null,
                  isFavorite: false,
                  isArchived: false,
                  useCount: 0,
                  sourcePath: null,
                  sourceHash: null,
                  importedAt: null,
                  createdAt: DateTime.now(),
                  updatedAt: DateTime.now(),
                );
            await repository.importBlocks([placed]);
            placed = await repository.moveBlock(placed.id, null);
          }
        } else {
          placed = source;
        }
        if (target.kind == PromptBlockTransferKind.folder) {
          if (placed.folderId != target.id) {
            placed = await repository.moveBlock(placed.id, target.id);
          }
        } else {
          if (!placed.isFavorite) {
            placed = await repository.toggleFavorite(placed.id);
          }
          if (target.kind == PromptBlockTransferKind.collection) {
            final collection = (await repository.load()).getCollection(
              target.id!,
            );
            if (collection == null || collection.isFolder) {
              throw StateError(currentL10n.blockLibrary_collectionMissing);
            }
            if (!collection.blockIds.contains(placed.id)) {
              await repository.toggleBlockInCollection(target.id!, placed.id);
            }
          }
          if (mode == PromptBlockTransferMode.move && placed.folderId != null) {
            await repository.moveBlock(placed.id, null);
          }
        }
        if (mode == PromptBlockTransferMode.move) {
          if (sourceCollectionId != null && sourceCollectionId != target.id) {
            final sourceNode = current.collectionById(sourceCollectionId);
            final sourceIds = sourceNode?.isFolder == true
                ? current.collections.getDescendantIds(sourceCollectionId)
                : {sourceCollectionId};
            for (final collectionId in sourceIds) {
              if (collectionId == target.id) continue;
              final collection = (await repository.load()).getCollection(
                collectionId,
              );
              if (collection?.isFolder == false &&
                  (collection?.blockIds.contains(source.id) ?? false)) {
                await repository.toggleBlockInCollection(
                  collectionId,
                  source.id,
                );
              }
            }
          }
          if (sourceFavorites &&
              target.kind == PromptBlockTransferKind.folder &&
              placed.isFavorite) {
            await repository.toggleFavorite(placed.id);
          }
          if (existing != null) {
            await repository.archiveBlockForReferences(source.id);
          }
        }
      }
      state = AsyncData(_toState(await repository.load()));
      await _discardThumbnails(oldThumbnails);
    } catch (error, stackTrace) {
      state = AsyncError(error, stackTrace);
      await _discardThumbnails(createdThumbnails);
      rethrow;
    }
  }

  Future<PromptBlockFolder> createFolder({
    required String name,
    String? parentId,
    int? sortOrder,
  }) {
    return _mutate(
      (repository) => repository.createFolder(
        name: name,
        parentId: parentId,
        sortOrder: sortOrder,
      ),
    );
  }

  Future<PromptBlockFolder> updateFolder(PromptBlockFolder folder) =>
      _mutate((repository) => repository.updateFolder(folder));

  Future<PromptBlockFolder> moveFolder(String folderId, String? newParentId) =>
      _mutate((repository) => repository.moveFolder(folderId, newParentId));

  Future<void> reorderBlocks(String? folderId, List<String> orderedIds) =>
      _mutate((repository) => repository.reorderBlocks(folderId, orderedIds));

  Future<void> insertFolderBeside(
    String folderId,
    String siblingId, {
    required bool after,
  }) => _mutate(
    (repository) =>
        repository.insertFolderBeside(folderId, siblingId, after: after),
  );

  Future<void> reorderFolders(String? parentId, List<String> orderedIds) =>
      _mutate((repository) => repository.reorderFolders(parentId, orderedIds));

  // ==================== 收藏集 ====================

  /// 创建收藏集（[isFolder]=false）或收藏文件夹（=true）。
  /// [parentId] 非空时必须指向一个收藏文件夹。
  Future<PromptBlockCollection> createCollection({
    required String name,
    String? parentId,
    bool isFolder = false,
  }) {
    return _mutate(
      (repository) => repository.createCollection(
        name: name,
        parentId: parentId,
        isFolder: isFolder,
      ),
    );
  }

  /// 重命名收藏集 / 收藏文件夹。
  Future<PromptBlockCollection> renameCollection(
    String collectionId,
    String name,
  ) async {
    final existing = state.valueOrNull?.collectionById(collectionId);
    if (existing == null) {
      throw StateError('Prompt block collection does not exist: $collectionId');
    }
    return _mutate(
      (repository) =>
          repository.updateCollection(existing.copyWith(name: name)),
    );
  }

  /// 移动收藏集 / 收藏文件夹到新父级（null=收藏区根级）。
  Future<PromptBlockCollection> moveCollection(
    String collectionId,
    String? newParentId,
  ) => _mutate(
    (repository) => repository.moveCollection(collectionId, newParentId),
  );

  /// 同级重排收藏集 / 收藏文件夹。
  Future<void> reorderCollections(String? parentId, List<String> orderedIds) =>
      _mutate(
        (repository) => repository.reorderCollections(parentId, orderedIds),
      );

  /// 删除收藏集 / 收藏文件夹（连带子树）；块本体不受影响。
  Future<void> deleteCollection(String collectionId) =>
      _mutate((repository) => repository.deleteCollection(collectionId));

  /// 切换块在收藏集中的成员关系，返回切换后的成员状态。
  /// 加入收藏集时顺带把块标记为已收藏（入集即收藏）。
  Future<bool> toggleBlockInCollection(String collectionId, String blockId) =>
      _mutate(
        (repository) =>
            repository.toggleBlockInCollection(collectionId, blockId),
      );

  Future<void> deleteFolder(
    String folderId, {
    required PromptBlockFolderDeleteMode mode,
    String? destinationFolderId,
  }) async {
    // 连删模式：先记下整棵子树内块的缩略图，删除成功后回收文件。
    final thumbnails = mode == PromptBlockFolderDeleteMode.deleteContents
        ? {
            for (final block
                in state.valueOrNull?.blocksInFolderTree(folderId) ??
                    const <PromptBlock>[])
              for (final image in block.thumbnails) image.path,
          }
        : const <String>{};
    await _mutate(
      (repository) => repository.deleteFolder(
        folderId,
        mode: mode,
        destinationFolderId: destinationFolderId,
      ),
    );
    await _discardThumbnails(thumbnails);
  }

  /// TXT 单文件导入：只新增，同来源已存在的文件跳过，不覆盖任何块。
  Future<PromptBlockExchangeResult> importTxtFiles({
    required List<String> paths,
    String? folderId,
  }) async {
    final files = await PromptBlockExchange.readTxtFiles(paths);
    final repository = ref.read(promptBlockRepositoryProvider);
    final plan = PromptBlockExchange.buildPlan(
      files: files,
      library: await repository.load(),
      folderChainOf: (_) => const [],
    );

    var created = 0;
    final toWrite = <PromptBlock>[];
    for (final item in plan.items) {
      if (item.action != PromptBlockExchangeAction.create) continue;
      toWrite.add(
        PromptBlock.create(
          title: item.file.title,
          content: item.file.content,
          folderId: folderId,
          sourcePath: item.file.path,
          sourceHash: item.file.hash,
          importedAt: DateTime.now(),
        ),
      );
      created++;
    }
    if (toWrite.isNotEmpty) {
      await _mutate((repository) => repository.importBlocks(toWrite));
    }
    return PromptBlockExchangeResult(
      created: created,
      updated: 0,
      skipped: plan.skipCount + plan.updateCount,
    );
  }

  /// 执行交换计划：新建条目写入，update 条目仅在 [updateChanged] 为真时
  /// 用来源内容刷新（用户显式确认过才覆盖）。
  ///
  /// 写入前在串行队列中重新读取最新库快照并校验冲突；外部 TXT 更新会清空过期显式
  /// `atoms`、同步译文待复核标记，保证正文、随机抽词与编辑改名一致。
  Future<PromptBlockExchangeResult> applyExchangePlan(
    PromptBlockExchangePlan plan, {
    bool updateChanged = false,
  }) {
    return _mutate((repository) async {
      final data = await repository.load();
      final now = DateTime.now();

      final existingSources = <String>{
        for (final block in data.blocks)
          if (block.sourcePath != null && block.sourcePath!.isNotEmpty)
            PromptBlockExchange.normalizeSourcePath(block.sourcePath!),
      };

      // 先完整校验所有待写条目与最新库状态是否冲突，再落盘，避免半写入。
      final resolvedUpdates = <PromptBlockExchangeItem, PromptBlock>{};
      for (final item in plan.items) {
        switch (item.action) {
          case PromptBlockExchangeAction.create:
            if (!existingSources.add(
              PromptBlockExchange.normalizeSourcePath(item.file.path),
            )) {
              throw StateError(currentL10n.bridge_conflict);
            }
          case PromptBlockExchangeAction.skipUnchanged:
            break;
          case PromptBlockExchangeAction.update:
            if (!updateChanged || item.existingBlock == null) break;
            final expected = item.existingBlock!;
            final current = data.getBlock(expected.id);
            if (current == null || current != expected) {
              throw StateError(currentL10n.bridge_conflict);
            }
            resolvedUpdates[item] = current;
        }
      }

      final folders = data.folders.toList();
      final newFolders = <PromptBlockFolder>[];
      final chainIds = <String, String?>{};
      final nextOrder = <String?, int>{
        for (final folder in data.folders)
          folder.id: _maxOrder(
            data.blocks.where((b) => b.folderId == folder.id),
          ),
        null: _maxOrder(data.blocks.where((b) => b.folderId == null)),
      };

      var created = 0;
      var updated = 0;
      final toWrite = <PromptBlock>[];
      for (final item in plan.items) {
        switch (item.action) {
          case PromptBlockExchangeAction.create:
            final folderId = _resolveFolderChainInMemory(
              folders,
              newFolders,
              chainIds,
              item.folderChain,
              now: now,
            );
            toWrite.add(
              PromptBlock.create(
                title: item.file.title,
                content: item.file.content,
                folderId: folderId,
                sortOrder: nextOrder[folderId] ?? 0,
                sourcePath: item.file.path,
                sourceHash: item.file.hash,
                importedAt: now,
                createdAt: now,
                updatedAt: now,
              ),
            );
            nextOrder[folderId] = (nextOrder[folderId] ?? -1) + 1;
            created++;
          case PromptBlockExchangeAction.skipUnchanged:
            break;
          case PromptBlockExchangeAction.update:
            final current = resolvedUpdates[item];
            if (current == null) break;
            final contentChanged = item.file.content != current.content;
            toWrite.add(
              current.copyWith(
                content: item.file.content,
                // 外部 TXT 只有纯文本，刷新正文后必须清掉旧的显式词片，
                // 否则随机抽词与后续仅改标题保存都会回读/反写过期片段。
                atoms: contentChanged ? null : current.atoms,
                sourceHash: item.file.hash,
                importedAt: now,
                updatedAt: now,
                readingTranslationNeedsReview:
                    current.readingTranslationNeedsReview ||
                    (current.readingTranslationZh != null &&
                        current.readingTranslationZh!.isNotEmpty &&
                        contentChanged),
              ),
            );
            updated++;
        }
      }
      if (newFolders.isNotEmpty || toWrite.isNotEmpty) {
        await repository.importLibraryEntities(
          folders: newFolders,
          blocks: toWrite,
        );
      }
      return PromptBlockExchangeResult(
        created: created,
        updated: updated,
        skipped: plan.items.length - created - updated,
      );
    });
  }

  /// 导出整库备份 JSON 结构（不落盘，由界面选择保存位置）。
  Future<Map<String, dynamic>> exportLibrary() async {
    final data = await ref.read(promptBlockRepositoryProvider).load();
    return PromptBlockExchange.exportLibraryJson(
      blocks: data.blocks,
      folders: data.folders,
      collections: data.collections,
    );
  }

  /// 导入库备份：同 ID 实体跳过，不覆盖既有内容；补齐收藏集目录、成员与排序，
  /// 并在串行事务中一次性原子写入，校验或落盘失败不留半导入数据。
  Future<PromptBlockLibraryImportSummary> importLibrary(
    Map<String, dynamic> json,
  ) {
    return _mutate((repository) async {
      final plan = PromptBlockExchange.planLibraryImport(
        json: json,
        library: await repository.load(),
      );
      if (plan.folders.isNotEmpty ||
          plan.blocks.isNotEmpty ||
          plan.collections.isNotEmpty) {
        await repository.importLibraryEntities(
          folders: plan.folders,
          blocks: plan.blocks,
          collections: plan.collections,
        );
      }
      return PromptBlockLibraryImportSummary(
        importedFolders: plan.folders.length,
        importedBlocks: plan.blocks.length,
        importedCollections: plan.collections.length,
        skippedFolders: plan.skippedFolders,
        skippedBlocks: plan.skippedBlocks,
        skippedCollections: plan.skippedCollections,
      );
    });
  }

  /// 在内存中逐级确保文件夹链存在，待所有块准备完毕后再原子落盘。
  String? _resolveFolderChainInMemory(
    List<PromptBlockFolder> folders,
    List<PromptBlockFolder> newFolders,
    Map<String, String?> chainIds,
    List<String> chain, {
    required DateTime now,
  }) {
    if (chain.isEmpty) return null;
    final key = chain.join('\u0000');
    if (chainIds.containsKey(key)) return chainIds[key];

    String? parentId;
    for (final name in chain) {
      final trimmed = name.trim();
      if (trimmed.isEmpty) continue;
      var existing = folders
          .where((f) => f.parentId == parentId && f.name == trimmed)
          .firstOrNull;
      if (existing == null) {
        var maxSort = -1;
        for (final sibling in folders.where((f) => f.parentId == parentId)) {
          if (sibling.sortOrder > maxSort) maxSort = sibling.sortOrder;
        }
        existing = PromptBlockFolder.create(
          name: trimmed,
          parentId: parentId,
          sortOrder: maxSort + 1,
          createdAt: now,
          updatedAt: now,
        );
        folders.add(existing);
        newFolders.add(existing);
      }
      parentId = existing.id;
    }
    chainIds[key] = parentId;
    return parentId;
  }

  int _maxOrder(Iterable<PromptBlock> blocks) {
    var maximum = -1;
    for (final block in blocks) {
      if (block.sortOrder > maximum) maximum = block.sortOrder;
    }
    return maximum + 1;
  }

  Future<void> _mutationTail = Future<void>.value();

  Future<T> _mutate<T>(
    Future<T> Function(PromptBlockRepository repository) action,
  ) => _serializeLibraryMutation(() => _performMutation(action));

  Future<T> _serializeLibraryMutation<T>(Future<T> Function() action) {
    final result = _mutationTail.then((_) => action());
    _mutationTail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return result;
  }

  Future<T> _performMutation<T>(
    Future<T> Function(PromptBlockRepository repository) action,
  ) async {
    final repository = ref.read(promptBlockRepositoryProvider);
    try {
      final result = await action(repository);
      state = AsyncData(_toState(await repository.load()));
      return result;
    } catch (error, stackTrace) {
      final previous = state.valueOrNull;
      state = previous == null
          ? AsyncError(error, stackTrace)
          : AsyncData(previous);
      rethrow;
    }
  }

  PromptBlockLibraryState _toState(PromptBlockLibraryData data) {
    return PromptBlockLibraryState(
      blocks: data.blocks,
      folders: data.folders,
      collections: data.collections,
    );
  }
}

/// 一次外部来源交换的执行结果。
class PromptBlockExchangeResult {
  PromptBlockExchangeResult({
    required this.created,
    required this.updated,
    required this.skipped,
  });

  final int created;
  final int updated;
  final int skipped;
}

/// 库备份导入结果。
class PromptBlockLibraryImportSummary {
  PromptBlockLibraryImportSummary({
    required this.importedFolders,
    required this.importedBlocks,
    this.importedCollections = 0,
    required this.skippedFolders,
    required this.skippedBlocks,
    this.skippedCollections = 0,
  });

  final int importedFolders;
  final int importedBlocks;
  final int importedCollections;
  final int skippedFolders;
  final int skippedBlocks;
  final int skippedCollections;
}
