import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as path;

import 'nai_resolution_adapter.dart';

/// ZIP 解包时单个图片槽位的读取结果（按归档顺序）。
class ZipImageEntry {
  const ZipImageEntry({
    required this.slotIndex,
    required this.name,
    this.data,
    this.error,
  });

  /// 图片文件在归档内所有图片条目中的 0-based 顺序槽位（忽略目录和非图片文件）。
  final int slotIndex;

  /// 归档内的条目文件名。
  final String name;

  /// 解压并校验成功后的独立图片字节（不共享整包缓冲区）；损坏时为 null。
  final Uint8List? data;

  /// 解压或校验失败原因；成功时为 null。
  final String? error;

  bool get isValid => data != null && error == null;
}

/// 按序逐条解压 ZIP 图片的会话句柄，避免整包同时驻留解压结果。
class ZipImageBatch {
  ZipImageBatch._({
    required Archive? archive,
    required List<ArchiveFile> imageFiles,
    this.archiveError,
    this.verifyCrc = true,
  }) : _archive = archive,
       _imageFiles = imageFiles;

  final Archive? _archive;
  final List<ArchiveFile> _imageFiles;

  /// 归档级解码错误（如 EOCD 缺失、本地文件头损坏）；为 null 表示目录解析成功。
  final String? archiveError;

  /// 是否校验每条目的 CRC-32 校验和。
  final bool verifyCrc;

  /// 归档内可识别的图片条目总数。
  int get totalImageEntries => _imageFiles.length;

  /// 解压并校验指定槽位的单张图片，并在读取后立即释放归档内部缓存引用。
  ZipImageEntry readEntry(int slotIndex) {
    final file = _imageFiles[slotIndex];
    try {
      final raw = file.content;
      if (raw is! List<int>) {
        return ZipImageEntry(
          slotIndex: slotIndex,
          name: file.name,
          error: 'Invalid archive entry content',
        );
      }

      final Uint8List bytes;
      if (raw is Uint8List) {
        // STORE 条目可能返回整包 zipBytes 的视图，复制单张字节以避免整包长期滞留内存。
        bytes = raw.buffer.lengthInBytes > raw.lengthInBytes
            ? Uint8List.fromList(raw)
            : raw;
      } else {
        bytes = Uint8List.fromList(raw);
      }

      if (bytes.isEmpty) {
        return ZipImageEntry(
          slotIndex: slotIndex,
          name: file.name,
          error: 'Empty image entry',
        );
      }

      if (verifyCrc && file.crc32 != null && getCrc32(bytes) != file.crc32) {
        return ZipImageEntry(
          slotIndex: slotIndex,
          name: file.name,
          error: 'Invalid CRC-32 checksum',
        );
      }

      // A valid archive checksum can also describe a non-image response.
      if (NaiResolutionAdapter.readImageSize(bytes) == null) {
        return ZipImageEntry(
          slotIndex: slotIndex,
          name: file.name,
          error: 'Invalid image data',
        );
      }
      return ZipImageEntry(slotIndex: slotIndex, name: file.name, data: bytes);
    } catch (e) {
      return ZipImageEntry(
        slotIndex: slotIndex,
        name: file.name,
        error: e.toString(),
      );
    } finally {
      file.closeSync();
    }
  }

  /// 释放所有尚未读取的归档条目引用。
  void close() {
    for (final file in _imageFiles) {
      file.closeSync();
    }
    _archive?.clear();
  }
}

/// ZIP 工具类 - 处理 NovelAI 返回的 ZIP 响应
class ZipUtils {
  ZipUtils._();

  static bool _isImageFile(ArchiveFile file) {
    if (!file.isFile) return false;
    final name = file.name.toLowerCase();
    return name.endsWith('.png') ||
        name.endsWith('.jpg') ||
        name.endsWith('.jpeg');
  }

  /// 仅解析 ZIP 中央目录和图片条目索引，不提前解压全部图片。
  ///
  /// 调用方通过 [ZipImageBatch.readEntry] 按归档顺序逐张解压与校验，
  /// 并在结束（含提前取消）时在 `finally` 中调用 [ZipImageBatch.close]。
  static ZipImageBatch openImageBatch(
    Uint8List zipBytes, {
    bool verifyCrc = true,
  }) {
    try {
      final archive = ZipDecoder().decodeBytes(zipBytes, verify: false);
      final imageFiles = <ArchiveFile>[
        for (final file in archive.files)
          if (_isImageFile(file)) file,
      ];
      return ZipImageBatch._(
        archive: archive,
        imageFiles: imageFiles,
        verifyCrc: verifyCrc,
      );
    } catch (e) {
      return ZipImageBatch._(
        archive: null,
        imageFiles: const [],
        archiveError: e.toString(),
        verifyCrc: verifyCrc,
      );
    }
  }

  /// 从 ZIP 二进制数据中提取第一张 PNG 图片
  ///
  /// NovelAI 的图像生成 API 返回 ZIP 格式的响应，
  /// 其中包含一个或多个 PNG 图片文件
  static Uint8List? extractFirstImage(Uint8List zipBytes) {
    try {
      final archive = ZipDecoder().decodeBytes(zipBytes);

      for (final file in archive.files) {
        if (file.isFile && file.name.toLowerCase().endsWith('.png')) {
          return Uint8List.fromList(file.content as List<int>);
        }
      }

      return null;
    } catch (e) {
      return null;
    }
  }

  /// 从 ZIP 中提取所有图片
  static List<Uint8List> extractAllImages(Uint8List zipBytes) {
    final images = <Uint8List>[];

    try {
      final archive = ZipDecoder().decodeBytes(zipBytes);

      for (final file in archive.files) {
        if (file.isFile) {
          final name = file.name.toLowerCase();
          if (name.endsWith('.png') ||
              name.endsWith('.jpg') ||
              name.endsWith('.jpeg')) {
            images.add(Uint8List.fromList(file.content as List<int>));
          }
        }
      }
    } catch (e) {
      // 解压失败返回空列表
    }

    return images;
  }

  /// 从 ZIP 中提取图片及其文件名
  static List<({String name, Uint8List data})> extractImagesWithNames(
    Uint8List zipBytes,
  ) {
    final results = <({String name, Uint8List data})>[];

    try {
      final archive = ZipDecoder().decodeBytes(zipBytes);

      for (final file in archive.files) {
        if (file.isFile) {
          final name = file.name.toLowerCase();
          if (name.endsWith('.png') ||
              name.endsWith('.jpg') ||
              name.endsWith('.jpeg')) {
            results.add((
              name: file.name,
              data: Uint8List.fromList(file.content as List<int>),
            ));
          }
        }
      }
    } catch (e) {
      // 解压失败返回空列表
    }

    return results;
  }

  /// 将多个图片文件打包成 ZIP 文件
  ///
  /// [imagePaths] 图片文件路径列表
  /// [outputPath] 输出 ZIP 文件的完整路径
  /// [onProgress] 进度回调 (当前索引, 总数)
  /// 返回是否成功
  static Future<bool> createZipFromImages(
    List<String> imagePaths,
    String outputPath, {
    void Function(int current, int total)? onProgress,
  }) async {
    try {
      final archive = await _archiveImages(imagePaths, onProgress: onProgress);

      if (archive.isEmpty) {
        return false;
      }

      final zipEncoder = ZipEncoder();
      final zipData = zipEncoder.encode(archive);

      if (zipData == null) {
        return false;
      }

      final outputFile = File(outputPath);
      await outputFile.writeAsBytes(zipData);

      return true;
    } catch (e) {
      return false;
    }
  }

  /// 将多个图片文件打包成 ZIP 字节数据
  ///
  /// [imagePaths] 图片文件路径列表
  /// 返回 ZIP 的字节数据，失败返回 null
  static Future<Uint8List?> createZipBytesFromImages(
    List<String> imagePaths,
  ) async {
    try {
      final archive = await _archiveImages(imagePaths);

      if (archive.isEmpty) {
        return null;
      }

      final zipEncoder = ZipEncoder();
      final zipData = zipEncoder.encode(archive);

      return zipData != null ? Uint8List.fromList(zipData) : null;
    } catch (e) {
      return null;
    }
  }

  static Future<Archive> _archiveImages(
    List<String> imagePaths, {
    void Function(int current, int total)? onProgress,
  }) async {
    final archive = Archive();
    final reserved = imagePaths
        .map((p) => path.basename(p).toLowerCase())
        .toSet();
    final used = <String>{};
    for (var i = 0; i < imagePaths.length; i++) {
      final imagePath = imagePaths[i];
      // 任一选中项读失败都使导出失败，不能返回缺图的成功包。
      final bytes = await File(imagePath).readAsBytes();
      final original = path.basename(imagePath);
      var name = original;
      if (used.contains(name.toLowerCase())) {
        final stem = path.basenameWithoutExtension(original);
        final extension = path.extension(original);
        var suffix = 2;
        do {
          name = '$stem (${suffix++})$extension';
        } while (used.contains(name.toLowerCase()) ||
            reserved.contains(name.toLowerCase()));
      }
      used.add(name.toLowerCase());
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
      onProgress?.call(i + 1, imagePaths.length);
    }
    return archive;
  }
}
