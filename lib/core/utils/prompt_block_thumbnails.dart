import 'dart:io';
import 'dart:typed_data';

import 'package:nai_launcher/core/utils/app_support_directory.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'thumbnail_image_normalizer.dart';

const String promptBlockThumbnailsFolderName = 'prompt_block_thumbnails';

/// 块预览图托管目录（`<user-data>/prompt_block_thumbnails/`）。
///
/// Windows 下位于启动器根目录旁 `user-data/prompt_block_thumbnails/`，与
/// `images/`、`vibes/`、`precise_refs/`、`hive/` 共享同一可迁移用户数据根，
/// 自动受便携更新、回滚与沙箱隔离保护。
Future<Directory> promptBlockThumbnailDirectory() async {
  return Directory(await getUserAssetPath(promptBlockThumbnailsFolderName));
}

/// 历史版本写入系统文档目录的旧托管目录（`Documents/prompt_block_thumbnails/`）。
Future<Directory> legacyPromptBlockThumbnailDirectory() async {
  final docDir = await getApplicationDocumentsDirectory();
  return Directory(p.join(docDir.path, promptBlockThumbnailsFolderName));
}

/// 归一化、压缩并保存块预览图到启动器 `user-data/prompt_block_thumbnails/`，
/// 返回落盘后的绝对路径。外部源文件此后被移动/删除不影响块显示。
Future<String> savePromptBlockThumbnail(
  Uint8List bytes, {
  String? fileStem,
}) async {
  final dir = await promptBlockThumbnailDirectory();
  return savePromptBlockThumbnailToDirectory(bytes, dir, fileStem: fileStem);
}

/// 归一化、压缩并保存块预览图到指定目录（供迁移与测试复用）。
Future<String> savePromptBlockThumbnailToDirectory(
  Uint8List bytes,
  Directory dir, {
  String? fileStem,
  int maxLongEdge = blockThumbnailMaxLongEdge,
  int jpegQuality = blockThumbnailJpegQuality,
}) async {
  final normalized = await normalizeBlockThumbnailImageAsync(
    bytes,
    maxLongEdge: maxLongEdge,
    jpegQuality: jpegQuality,
  );
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  final stem = (fileStem != null && fileStem.isNotEmpty)
      ? fileStem
      : const Uuid().v4();
  final targetPath = p.join(dir.path, '$stem${normalized.extension}');
  final tempFile = File('$targetPath.${const Uuid().v4()}.tmp');
  try {
    await tempFile.writeAsBytes(normalized.bytes, flush: true);
    final targetFile = File(targetPath);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await tempFile.rename(targetPath);
  } catch (_) {
    try {
      if (await tempFile.exists()) await tempFile.delete();
    } catch (_) {}
    rethrow;
  }
  return targetPath;
}

/// 判断路径是否位于当前或历史托管预览图目录内。
bool isPathWithinDirectory(String candidatePath, String directoryPath) {
  final normalizedCandidate = p.normalize(p.absolute(candidatePath));
  final normalizedDir = p.normalize(p.absolute(directoryPath));
  if (Platform.isWindows) {
    return p.isWithin(
      normalizedDir.toLowerCase(),
      normalizedCandidate.toLowerCase(),
    );
  }
  return p.isWithin(normalizedDir, normalizedCandidate);
}

/// 删除托管目录内的块预览图（兼容当前 `user-data` 与旧 `Documents` 托管目录）；
/// 目录外路径（外部源文件）一律不动。
Future<void> deletePromptBlockThumbnail(String? thumbnailPath) async {
  if (thumbnailPath == null || thumbnailPath.isEmpty) return;
  try {
    final currentDir = await promptBlockThumbnailDirectory();
    var managed = isPathWithinDirectory(thumbnailPath, currentDir.path);
    if (!managed) {
      try {
        final legacyDir = await legacyPromptBlockThumbnailDirectory();
        managed = isPathWithinDirectory(thumbnailPath, legacyDir.path);
      } catch (_) {
        // 无法解析旧文档目录时不阻塞清理。
      }
    }
    if (!managed) return;
    final file = File(thumbnailPath);
    if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {
    // 清理失败不影响主流程
  }
}
