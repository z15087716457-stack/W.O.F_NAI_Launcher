import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../../core/cache/danbooru_image_cache_manager.dart';
import '../../models/online_gallery/gallery_item.dart';
import '../../models/online_gallery/gallery_source.dart';

class OnlineGalleryDownloadService {
  const OnlineGalleryDownloadService();

  Future<(int success, int failed)> download({
    required List<GalleryItem> items,
    required String directory,
    required Future<GalleryDetail> Function(GalleryItem) resolve,
    bool all = false,
    int mediaIndex = 0,
    void Function(int completed, int total)? progress,
  }) async {
    final jobs = <(GalleryItem, GalleryMedia, int)>[];
    var failed = 0;
    for (var start = 0; start < items.length; start += 3) {
      await Future.wait(
        items.sublist(start, min(start + 3, items.length)).map((item) async {
          try {
            final detail =
                item.sourceId == GallerySourceId.aiTag ||
                    item.sourceId == GallerySourceId.codexAtlas
                ? await resolve(item)
                : GalleryDetail(item: item, media: [item.cover]);
            if (detail.media.isEmpty ||
                (!all &&
                    (mediaIndex < 0 || mediaIndex >= detail.media.length))) {
              failed++;
              return;
            }
            for (var index = 0; index < detail.media.length; index++) {
              if (all || index == mediaIndex) {
                jobs.add((detail.item, detail.media[index], index));
              }
            }
          } catch (_) {
            failed++;
          }
        }),
      );
    }
    var success = 0;
    var completed = 0;
    progress?.call(0, jobs.length);
    for (var start = 0; start < jobs.length; start += 3) {
      await Future.wait(
        jobs.sublist(start, min(start + 3, jobs.length)).map((job) async {
          final (item, media, index) = job;
          try {
            if (media.downloadUrl.isEmpty) {
              throw StateError('Media URL is empty');
            }
            await saveMedia(media, directory, fileName(item, media, index));
            success++;
          } catch (_) {
            failed++;
          }
          completed++;
          progress?.call(completed, jobs.length);
        }),
      );
    }
    return (success, failed);
  }

  static String fileName(GalleryItem item, GalleryMedia media, int index) {
    final explicit = (media.extension ?? '').trim().replaceFirst('.', '');
    final fromUrl = p
        .extension(Uri.parse(media.downloadUrl).path)
        .replaceFirst('.', '');
    final extension = explicit.isNotEmpty ? explicit : fromUrl;
    final safeExtension = RegExp(r'^[a-zA-Z0-9]{1,8}$').hasMatch(extension)
        ? extension.toLowerCase()
        : 'webp';
    return '${item.sourceId.key}_${item.id}_p${(index + 1).toString().padLeft(2, '0')}.$safeExtension';
  }

  /// 根据文件头识别真实媒体扩展名；未知字节返回 null（不干扰合成单测）。
  static String? detectMediaExtension(List<int> bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return 'png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38) {
      return 'gif';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    if (bytes.length >= 12 &&
        bytes[4] == 0x66 &&
        bytes[5] == 0x74 &&
        bytes[6] == 0x79 &&
        bytes[7] == 0x70) {
      return 'mp4';
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x1A &&
        bytes[1] == 0x45 &&
        bytes[2] == 0xDF &&
        bytes[3] == 0xA3) {
      return 'webm';
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04) {
      return 'zip';
    }
    return null;
  }

  Future<void> saveMedia(
    GalleryMedia media,
    String directory,
    String name,
  ) async {
    final bytes = await mediaBytes(media);
    final detected = detectMediaExtension(bytes);
    final plannedExt = p.extension(name).replaceFirst('.', '').toLowerCase();
    const stillImageExts = {'png', 'jpg', 'jpeg', 'gif', 'webp'};
    const containerExts = {'mp4', 'webm', 'zip'};
    if (detected != null) {
      // 严禁把缩略图/静态图片冒充视频或动态包保存。
      if (containerExts.contains(plannedExt) &&
          stillImageExts.contains(detected)) {
        throw StateError('original_unavailable');
      }
      final alignedName =
          plannedExt == detected || (plannedExt == 'jpeg' && detected == 'jpg')
          ? name
          : '${p.basenameWithoutExtension(name)}.$detected';
      await saveBytes(bytes, directory, alignedName);
      return;
    }
    await saveBytes(bytes, directory, name);
  }

  Future<String> saveBytes(
    List<int> bytes,
    String directory,
    String name,
  ) async {
    for (var suffix = 0; ; suffix++) {
      final candidate = p.join(
        directory,
        suffix == 0
            ? name
            : '${p.basenameWithoutExtension(name)}_$suffix${p.extension(name)}',
      );
      final file = File(candidate);
      try {
        await file.create(exclusive: true);
      } on FileSystemException {
        if (!await file.exists()) rethrow;
        continue;
      }
      try {
        await file.writeAsBytes(bytes, flush: true);
      } catch (_) {
        await file.delete();
        rethrow;
      }
      return file.path;
    }
  }

  Future<List<int>> mediaBytes(GalleryMedia media) =>
      bytesForUrl(media.downloadUrl);

  Future<Uint8List> bytesForUrl(String url) async {
    final source = await DanbooruImageCacheManager.instance.getSingleFile(
      url,
      key: onlineGalleryImageCacheKeyForUrl(url),
      headers: onlineGalleryImageHeadersForUrl(url),
    );
    return source.readAsBytes();
  }
}
