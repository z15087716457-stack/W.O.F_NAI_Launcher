import 'package:dio/dio.dart';

import '../../../models/codex_atlas/codex_atlas_models.dart';
import '../../../models/online_gallery/gallery_item.dart';
import '../../../models/online_gallery/gallery_source.dart';
import '../../../services/codex_atlas/codex_atlas_repository.dart';
import 'gallery_source_adapter.dart';

/// 法典图鉴的通用 [GallerySourceAdapter] 适配器：
/// 供共享管线（如 Agent `online_gallery` 工具、共享下载管线）透明检索与读取词条；
/// 主界面则由 `codexAtlasProvider` 提供全功能图鉴浏览体验。
class CodexAtlasGallerySourceAdapter extends GallerySourceAdapter {
  CodexAtlasGallerySourceAdapter({required this.repository});

  final CodexAtlasRepository repository;

  @override
  GallerySourceId get sourceId => GallerySourceId.codexAtlas;

  @override
  Future<GalleryPage> search(
    GallerySearchRequest request, {
    CancelToken? cancelToken,
  }) async {
    try {
      final boot = await repository.bootstrap(cancelToken: cancelToken);
      if (boot.codexes.isEmpty) {
        return GalleryPage(
          items: const [],
          cursor: request.cursor,
          nextCursor: null,
          hasMore: false,
          total: 0,
          rawItemCount: 0,
        );
      }
      final targetBook = boot.codexes.firstWhere(
        (b) => b.id == CodexArtistStyleIndex.styleCodexId,
        orElse: () => boot.codexes.first,
      );
      final bookData = await repository.loadBook(
        targetBook,
        cancelToken: cancelToken,
      );
      final combinedQuery = [
        request.query.trim(),
        if (request.prompt.trim().isNotEmpty) 'prompt:${request.prompt.trim()}',
      ].where((s) => s.isNotEmpty).join(' ');
      final matched = <CodexEntry>[];
      for (final entry in bookData.entries) {
        if (entry.isNsfw) continue;
        if (combinedQuery.isNotEmpty &&
            !codexMatchesQuery(
              entry,
              combinedQuery,
              isFavorite: false,
              hasOriginal: entry.allowsOriginal(targetBook),
              bookTitle: targetBook.title,
            )) {
          continue;
        }
        matched.add(entry);
      }
      final page = galleryCursorPage(request.cursor);
      final start = (page - 1) * request.pageSize;
      if (start >= matched.length) {
        return GalleryPage(
          items: const [],
          cursor: '$page',
          nextCursor: null,
          hasMore: false,
          total: matched.length,
          rawItemCount: 0,
        );
      }
      final slice = matched.skip(start).take(request.pageSize).toList();
      final items = [
        for (var i = 0; i < slice.length; i++)
          _toGalleryItem(
            slice[i],
            targetBook,
            fallbackId: start + i + 1,
          ),
      ];
      final hasMore = start + slice.length < matched.length;
      return GalleryPage(
        items: List.unmodifiable(items),
        cursor: '$page',
        nextCursor: hasMore ? '${page + 1}' : null,
        hasMore: hasMore,
        total: matched.length,
        rawItemCount: slice.length,
      );
    } on DioException catch (error) {
      throw mapGalleryDioException(error, sourceId);
    }
  }

  @override
  Future<GalleryDetail> detail(
    GalleryItem item, {
    CancelToken? cancelToken,
  }) async {
    final codexId = item.rawSourceMetadata['codexId']?.toString();
    final entryId = item.rawSourceMetadata['entryId']?.toString();
    if (codexId == null || entryId == null) {
      return GalleryDetail(item: item, media: [item.cover]);
    }
    final boot = await repository.bootstrap(cancelToken: cancelToken);
    final book = boot.codexes.where((b) => b.id == codexId).firstOrNull;
    if (book == null) {
      return GalleryDetail(item: item, media: [item.cover]);
    }
    final data = await repository.loadBook(book, cancelToken: cancelToken);
    final entry = data.entries.where((e) => e.id == entryId).firstOrNull;
    if (entry == null) {
      return GalleryDetail(item: item, media: [item.cover]);
    }
    final media = [
      for (var i = 0; i < entry.normalizedImages.length; i++)
        _toGalleryMedia(entry, entry.normalizedImages[i], book, i),
    ];
    return GalleryDetail(
      item: item,
      media: media.isEmpty ? [item.cover] : media,
      description: entry.note.isNotEmpty ? entry.note : null,
    );
  }

  GalleryItem _toGalleryItem(
    CodexEntry entry,
    CodexBookMeta book, {
    required int fallbackId,
  }) {
    final images = entry.normalizedImages;
    final cover = images.isNotEmpty
        ? _toGalleryMedia(entry, images.first, book, 0)
        : GalleryMedia(
            id: entry.id,
            prompt: entry.tags,
            negativePrompt: entry.negative,
          );
    return GalleryItem(
      id: _stableNumericId(entry.stableKey, fallbackId),
      sourceId: GallerySourceId.codexAtlas,
      site: GallerySourceId.codexAtlas.key,
      title: entry.title,
      author: entry.credit.isNotEmpty ? entry.credit : book.author,
      description: entry.note.isNotEmpty ? entry.note : null,
      aiType: book.exampleModel.isNotEmpty ? book.exampleModel : 'NAI',
      width: cover.width,
      height: cover.height,
      tags: entry.path,
      cover: cover,
      mediaCount: images.isEmpty ? 1 : images.length,
      previewFileUrl: cover.previewUrl,
      largeFileUrl: cover.displayUrl,
      fileUrl: cover.downloadUrl,
      rawSourceMetadata: {
        'codexId': entry.codexId,
        'entryId': entry.id,
        'bookTitle': book.title,
      },
    );
  }

  GalleryMedia _toGalleryMedia(
    CodexEntry entry,
    CodexImageItem image,
    CodexBookMeta book,
    int index,
  ) {
    final preview = repository.imageUrl(
      entry.effectiveAssetCodexId,
      image.path,
      original: false,
      assetRev: entry.assetRev,
      book: book,
    );
    final hasOrig = entry.allowsOriginal(book) &&
        image.hasOriginal &&
        image.original.isNotEmpty;
    final download = hasOrig
        ? repository.imageUrl(
            entry.effectiveAssetCodexId,
            image.original,
            original: true,
            assetRev: entry.assetRev,
            book: book,
          )
        : preview;
    return GalleryMedia(
      id: '${entry.id}#$index',
      previewUrl: preview,
      displayUrl: preview,
      downloadUrl: download,
      width: image.width > 0 ? image.width : entry.imageWidth,
      height: image.height > 0 ? image.height : entry.imageHeight,
      prompt: image.rawTag.isNotEmpty ? image.rawTag : entry.tags,
      negativePrompt: image.negative ?? entry.negative,
    );
  }

  static int _stableNumericId(String stableKey, int fallback) {
    var hash = 0x811c9dc5;
    for (final unit in stableKey.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash == 0 ? fallback : hash;
  }
}
