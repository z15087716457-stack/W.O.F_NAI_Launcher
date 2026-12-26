import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:collection/collection.dart';

import '../../core/utils/localization_extension.dart';
import '../../core/utils/prompt_block_thumbnails.dart';
import '../../data/models/prompt_block/prompt_block.dart';
import '../../data/models/prompt_block/prompt_block_palette_entry.dart';
import '../../data/models/prompt_block/prompt_block_collection.dart';
import '../providers/prompt_block_library_provider.dart';
import '../ui/blocks/blocks_contract.dart';
import 'blocks_mapping.dart';
import 'blocks_platform.dart';

final blocksLibraryBackendProvider = Provider<BlocksLibraryBackend>(
  (ref) => BlocksLibraryBackend(ref),
);

class BlocksDeletion {
  BlocksDeletion(
    this.blocks,
    this.collections,
    this.thumbnails,
    this.paletteIds,
  );
  final List<PromptBlock> blocks;
  final List<PromptBlockCollection> collections;
  final Map<String, Uint8List> thumbnails;
  final List<String> paletteIds;
  bool restored = false;
}

class BlocksLibraryBackend {
  BlocksLibraryBackend(this.ref);
  final Ref ref;
  Future<void> _pending = Future.value();
  PromptBlockLibraryState get library =>
      ref.read(promptBlockLibraryNotifierProvider).requireValue;
  PromptBlockLibraryNotifier get notifier =>
      ref.read(promptBlockLibraryNotifierProvider.notifier);

  Future<T> serialize<T>(Future<T> Function() operation) {
    final next = _pending.then((_) => operation());
    _pending = next.then((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }

  PromptBlock requireBlock(String id) =>
      library.blockById(id) ??
      (throw StateError(currentL10n.promptBlockPill_missing));

  List<PromptBlockTag> tagsOf(List<BlockTag> tags) {
    final byName = <String, PromptBlockTag>{};
    for (final tag in tags) {
      final name = tag.name.trim();
      if (name.isNotEmpty) {
        byName.putIfAbsent(
          name,
          () => PromptBlockTag(name: name, color: blockColorString(tag.color)),
        );
      }
    }
    return byName.values.toList();
  }

  Future<void> discardUnusedThumbnail(String path) async {
    try {
      final blocks = await ref.read(promptBlockStorageProvider).getBlocks();
      if (!blocks.any((b) => b.thumbnails.any((image) => image.path == path))) {
        await deletePromptBlockThumbnail(path);
      }
    } catch (_) {}
  }

  Future<PromptBlock> save(
    BlockDraft draft, {
    String? id,
    PromptBlock? expected,
    bool isFavorite = false,
  }) => serialize(() async {
    final before = id == null ? null : requireBlock(id);
    if (expected != null && before != expected) {
      throw StateError(currentL10n.bridge_conflict);
    }
    final createdThumbnails = <String>[];
    try {
      final images = <PromptBlockThumbnail>[];
      if (!draft.clearThumb) {
        for (final (index, thumb) in draft.thumbs.indexed) {
          String? path = thumb.path;
          if (thumb.pickToken case final token?) {
            path = await ref.read(blocksPlatformProvider).saveThumbnail(token);
            createdThumbnails.add(path);
          } else if (thumb.image case MemoryImage(
            :final bytes,
          ) when path == null) {
            path = await savePromptBlockThumbnail(bytes);
            createdThumbnails.add(path);
          }
          path ??= before?.thumbnails.elementAtOrNull(index)?.path;
          if (path == null) throw StateError('Missing block preview source');
          images.add(
            PromptBlockThumbnail(
              path: path,
              offsetX: thumb.offsetX,
              offsetY: thumb.offsetY,
              scale: thumb.scale,
            ),
          );
        }
        if (draft.thumbs.isEmpty && before != null) {
          images.addAll(before.thumbnails);
        }
      }
      final cover = images.firstOrNull;
      final thumbnail = cover?.path;
      if (id != null && requireBlock(id) != before) {
        throw StateError(currentL10n.bridge_conflict);
      }
      // A custom roll pool (including an explicitly empty pool) can differ
      // from the rendered text. A title-only edit must preserve both.
      final keepPositive =
          before != null &&
          draft.atoms != null &&
          const ListEquality<String>().equals(draft.atoms, before.atomsOrSplit);
      final atoms = keepPositive ? before.atoms : draft.atoms;
      final content = keepPositive
          ? before.content
          : atoms?.join(', ') ?? draft.text ?? '';
      final keepNegative =
          before != null &&
          const ListEquality<String>().equals(
            draft.negativeAtoms,
            before.negativeAtomsOrSplit,
          );
      final negativeAtoms = keepNegative
          ? before.negativeAtoms
          : draft.negativeAtoms;
      final negative = keepNegative
          ? before.negativeContent
          : draft.negativeAtoms.join(', ');
      final tags = tagsOf(draft.tags);
      final params = storedBlockParams(draft.params);
      final result = before == null
          ? await notifier.createBlock(
              title: draft.title,
              content: content,
              atoms: atoms,
              negativeContent: negative,
              negativeAtoms: negativeAtoms,
              folderId: draft.folderId,
              isFavorite: isFavorite,
              color: blockColorString(draft.color),
              appearance: draft.look.name,
              iconName: draft.icon,
              tags: tags,
              generationSettings: params,
              thumbnail: thumbnail,
              thumbnailOffsetX: cover?.offsetX ?? 0,
              thumbnailOffsetY: cover?.offsetY ?? 0,
              thumbnailScale: cover?.scale ?? 1,
              additionalThumbnails: images.skip(1).toList(),
            )
          : await notifier.updateBlock(
              before.copyWith(
                title: draft.title.trim(),
                content: content,
                atoms: atoms,
                negativeContent: negative,
                negativeAtoms: negativeAtoms,
                folderId: draft.folderId,
                color: blockColorString(draft.color),
                appearance: draft.look.name,
                iconName: draft.icon,
                tags: tags,
                generationSettings: params,
                thumbnail: thumbnail,
                thumbnailOffsetX: cover?.offsetX ?? 0,
                thumbnailOffsetY: cover?.offsetY ?? 0,
                thumbnailScale: cover?.scale ?? 1,
                additionalThumbnails: images.skip(1).toList(),
                readingTranslationNeedsReview:
                    before.readingTranslationNeedsReview ||
                    (before.readingTranslationZh != null &&
                        content != before.content),
              ),
            );
      for (final old in before?.thumbnails ?? const <PromptBlockThumbnail>[]) {
        if (!images.any((image) => image.path == old.path)) {
          await discardUnusedThumbnail(old.path);
        }
      }
      return result;
    } catch (_) {
      for (final path in createdThumbnails) {
        await discardUnusedThumbnail(path);
      }
      rethrow;
    }
  });

  Future<void> patch(String id, BlockPatch patch) => serialize(() async {
    final b = requireBlock(id);
    await notifier.updateBlock(
      b.copyWith(
        title: patch.title?.trim() ?? b.title,
        color: patch.color == null ? b.color : blockColorString(patch.color!),
        iconName: patch.clearIcon ? null : patch.icon ?? b.iconName,
        appearance: patch.look?.name ?? b.appearance,
        folderId: patch.toRoot ? null : patch.folderId ?? b.folderId,
        tags: patch.tags == null ? b.tags : tagsOf(patch.tags!),
      ),
    );
  });

  Future<void> mapBlocks(
    List<String> ids,
    PromptBlock Function(PromptBlock) change,
  ) => serialize(() async {
    for (final id in ids.toSet()) {
      final b = library.blockById(id);
      if (b != null) await notifier.updateBlock(change(b));
    }
  });

  Future<PromptBlock> duplicate(String id) => serialize(() async {
    final b = requireBlock(id);
    final storage = ref.read(promptBlockStorageProvider);
    final siblings = library.blocksInFolder(b.folderId);
    final copiedImages = <PromptBlockThumbnail>[];
    try {
      for (final image in b.thumbnails) {
        copiedImages.add(
          image.copyWith(
            path: await savePromptBlockThumbnail(
              await File(image.path).readAsBytes(),
            ),
          ),
        );
      }
      final clone = PromptBlock.create(
        title: '${b.displayTitle} ${currentL10n.blocks_duplicate}',
        content: b.content,
        lineageId: b.lineageKey,
        atoms: b.atoms,
        negativeContent: b.negativeContent,
        negativeAtoms: b.negativeAtoms,
        generationSettings: b.generationSettings,
        tags: b.tags,
        folderId: b.folderId,
        color: b.color,
        appearance: b.appearance,
        iconName: b.iconName,
        isFavorite: b.isFavorite,
        readingTranslationZh: b.readingTranslationZh,
        readingTranslationMarks: b.readingTranslationMarks,
        readingTranslationNeedsReview: b.readingTranslationNeedsReview,
        readingTranslationLanguageCode: b.readingTranslationLanguageCode,
        readingTranslationEdited: b.readingTranslationEdited,
      ).withThumbnails(copiedImages);
      if (await storage.getBlock(id) != b || requireBlock(id) != b) {
        throw StateError(currentL10n.bridge_conflict);
      }
      await storage.putBlock(clone);
      final ids = siblings.map((b) => b.id).toList();
      ids.insert(ids.indexOf(id) + 1, clone.id);
      await notifier.reorderBlocks(b.folderId, ids);
      return library.blockById(clone.id)!;
    } finally {
      for (final image in copiedImages) {
        await discardUnusedThumbnail(image.path);
      }
    }
  });

  Future<void> reorder(String id, String? beforeId) => serialize(() async {
    final b = requireBlock(id);
    final siblings = library
        .blocksInFolder(b.folderId)
        .map((b) => b.id)
        .toList();
    if (id == beforeId || (beforeId != null && !siblings.contains(beforeId))) {
      return;
    }
    siblings.remove(id);
    siblings.insert(
      beforeId == null ? siblings.length : siblings.indexOf(beforeId),
      id,
    );
    await notifier.reorderBlocks(b.folderId, siblings);
  });

  Future<void> addToCollection(
    List<String> ids,
    String collectionId, {
    String? sourceCollectionId,
  }) => serialize(() async {
    final target = library.collectionById(collectionId);
    if (target == null || target.isFolder) {
      throw StateError(currentL10n.blockLibrary_collectionMissing);
    }
    for (final id in ids.toSet()) {
      requireBlock(id);
      if (library.collectionById(collectionId)?.blockIds.contains(id) != true) {
        await notifier.toggleBlockInCollection(collectionId, id);
      }
      if (sourceCollectionId == null || sourceCollectionId == collectionId) {
        continue;
      }
      final source = library.collectionById(sourceCollectionId);
      final sources = source?.isFolder == true
          ? library.collections.getDescendantIds(sourceCollectionId)
          : {sourceCollectionId};
      for (final sourceId in sources) {
        if (sourceId != collectionId &&
            library.collectionById(sourceId)?.blockIds.contains(id) == true) {
          await notifier.toggleBlockInCollection(sourceId, id);
        }
      }
    }
  });

  Future<void> removeFromCollection(List<String> ids, String collectionId) =>
      serialize(() async {
        for (final id in ids.toSet()) {
          if (library.collectionById(collectionId)?.blockIds.contains(id) ==
              true) {
            await notifier.toggleBlockInCollection(collectionId, id);
          }
        }
      });

  Future<void> changeTag(
    String name, {
    String? newName,
    String? color,
    bool delete = false,
  }) => serialize(() async {
    final ids = library.blocks
        .where((b) => b.tags.any((t) => t.name == name))
        .map((b) => b.id)
        .toList();
    for (final id in ids) {
      final b = requireBlock(id);
      final tags = <String, PromptBlockTag>{};
      for (final t in b.tags) {
        if (t.name == name && delete) continue;
        final next = t.name == name
            ? t.copyWith(
                name: newName?.trim() ?? t.name,
                color: color ?? t.color,
              )
            : t;
        if (next.name.isNotEmpty) {
          tags.putIfAbsent(next.name, () => next);
        }
      }
      await notifier.updateBlock(b.copyWith(tags: tags.values.toList()));
    }
  });

  Future<BlocksDeletion> delete(List<String> ids) => serialize(() async {
    final blocks = [
      for (final id in ids.toSet())
        if (library.blockById(id) case final b?) b,
    ];
    final thumbnails = <String, Uint8List>{};
    for (final b in blocks) {
      for (final image in b.thumbnails) {
        if (await File(image.path).exists()) {
          thumbnails[image.path] = await File(image.path).readAsBytes();
        }
      }
    }
    final snapshot = BlocksDeletion(blocks, library.collections, thumbnails, [
      for (final entry
          in await ref.read(promptBlockStorageProvider).getPaletteEntries())
        if (entry.temp == null) entry.id,
    ]);
    for (final b in blocks) {
      if (library.blockById(b.id) != b) {
        throw StateError(currentL10n.bridge_conflict);
      }
    }
    await notifier.deleteBlocks(blocks.map((b) => b.id).toList());
    return snapshot;
  });

  Future<void> undo(BlocksDeletion deletion) => serialize(() async {
    if (deletion.restored) return;
    final storage = ref.read(promptBlockStorageProvider);
    for (final b in deletion.blocks) {
      if (await storage.getBlock(b.id) != null) {
        throw StateError(currentL10n.bridge_conflict);
      }
    }
    for (final b in deletion.blocks) {
      final images = <PromptBlockThumbnail>[];
      for (final image in b.thumbnails) {
        final bytes = deletion.thumbnails[image.path];
        if (bytes != null) {
          images.add(
            image.copyWith(path: await savePromptBlockThumbnail(bytes)),
          );
        }
      }
      await storage.putBlock(
        b
            .withThumbnails(images)
            .copyWith(
              folderId:
                  b.folderId == null || library.folderById(b.folderId!) != null
                  ? b.folderId
                  : null,
            ),
      );
    }
    final restoredIds = deletion.blocks.map((b) => b.id).toSet();
    for (final old in deletion.collections) {
      final current = await storage.getCollection(old.id);
      if (current == null) continue;
      await storage.putCollection(
        current.copyWith(
          blockIds: {
            ...current.blockIds,
            ...old.blockIds.where(restoredIds.contains),
          }.toList(),
        ),
      );
    }
    await storage.updatePaletteEntries((palette) {
      final ids = palette.map((entry) => entry.id).toSet();
      return [
        ...palette,
        for (final id in deletion.paletteIds)
          if (restoredIds.contains(id) && !ids.contains(id))
            PromptBlockPaletteEntry.library(id),
      ];
    });
    deletion.restored = true;
    await notifier.refresh();
  });
}
