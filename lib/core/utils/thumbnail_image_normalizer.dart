import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 词库预览图导入支持的扩展名；文件选择器必须复用此列表，避免格式漂移。
const supportedThumbnailImageExtensions = <String>[
  'png',
  'jpg',
  'jpeg',
  'jpe',
  'jfif',
  'webp',
  'gif',
  'bmp',
  'tif',
  'tiff',
  'tga',
  'ico',
];

/// 块预览图压缩默认参数：兼顾 2K/4K 高分屏与最高 3× 裁剪缩放的清晰余量，
/// 同时较原尺寸无损 PNG 缩减约 85–90% 磁盘占用。
const int blockThumbnailMaxLongEdge = 1200;
const int blockThumbnailJpegQuality = 88;

/// 归一化并压缩后的块预览图产物。
class NormalizedBlockThumbnail {
  const NormalizedBlockThumbnail({
    required this.bytes,
    required this.extension,
    required this.width,
    required this.height,
    required this.hasTransparency,
  });

  final Uint8List bytes;

  /// 包含前导点的目标扩展名（`.jpg` 或 `.png`）。
  final String extension;
  final int width;
  final int height;
  final bool hasTransparency;
}

/// 将不同来源的预览图统一转换为 Flutter 可稳定显示的 PNG。
///
/// 保留给需要 PNG 载体的调用方（如 Vibe 嵌入 PNG 导出）；块预览图请使用
/// [normalizeBlockThumbnailImage] 或 [normalizeBlockThumbnailImageAsync]。
Uint8List normalizeThumbnailImageToPng(Uint8List bytes) {
  final oriented = _decodeAndOrient(bytes);
  return Uint8List.fromList(img.encodePng(oriented));
}

/// 将块预览图按长边上限缩放并压缩：
/// - 超过 [maxLongEdge] 时等比缩放，未超过则保留原分辨率；
/// - 检测像素级真实透明通道：仅当存在透明像素时存为 PNG，否则编码为
///   4:4:4 JPEG（保留二次元细线条清晰度，避免红蓝边缘色度发糊）。
NormalizedBlockThumbnail normalizeBlockThumbnailImage(
  Uint8List bytes, {
  int maxLongEdge = blockThumbnailMaxLongEdge,
  int jpegQuality = blockThumbnailJpegQuality,
}) {
  if (maxLongEdge <= 0) {
    throw ArgumentError.value(maxLongEdge, 'maxLongEdge', 'Must be positive');
  }
  var image = _decodeAndOrient(bytes);
  final longEdge = math.max(image.width, image.height);
  if (longEdge > maxLongEdge) {
    final scaleRatio = longEdge / maxLongEdge;
    final interpolation = scaleRatio > 2.0
        ? img.Interpolation.average
        : img.Interpolation.cubic;
    image = img.copyResize(
      image,
      width: image.width >= image.height ? maxLongEdge : null,
      height: image.height > image.width ? maxLongEdge : null,
      interpolation: interpolation,
    );
  }

  // 清除已烘焙的方向 EXIF 与冗长元数据，避免膨胀预览图体积。
  image.exif.clear();

  final hasTransparency = _hasMeaningfulTransparency(image);
  final encoded = hasTransparency
      ? img.encodePng(image, level: 6)
      : img.encodeJpg(
          image,
          quality: jpegQuality.clamp(1, 100),
          chroma: img.JpegChroma.yuv444,
        );
  return NormalizedBlockThumbnail(
    bytes: Uint8List.fromList(encoded),
    extension: hasTransparency ? '.png' : '.jpg',
    width: image.width,
    height: image.height,
    hasTransparency: hasTransparency,
  );
}

/// 在独立 Isolate 中执行块预览图缩放与压缩，避免阻塞 UI 线程。
Future<NormalizedBlockThumbnail> normalizeBlockThumbnailImageAsync(
  Uint8List bytes, {
  int maxLongEdge = blockThumbnailMaxLongEdge,
  int jpegQuality = blockThumbnailJpegQuality,
}) {
  final args = (bytes, maxLongEdge, jpegQuality);
  return Isolate.run(() => _normalizeBlockThumbnailIsolate(args));
}

NormalizedBlockThumbnail _normalizeBlockThumbnailIsolate(
  (Uint8List, int, int) args,
) {
  final (bytes, maxLongEdge, jpegQuality) = args;
  return normalizeBlockThumbnailImage(
    bytes,
    maxLongEdge: maxLongEdge,
    jpegQuality: jpegQuality,
  );
}

img.Image _decodeAndOrient(Uint8List bytes) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } on RangeError {
    throw const FormatException('Unsupported or corrupt image data');
  }
  if (decoded == null) {
    throw const FormatException('Unsupported or corrupt image data');
  }
  return img.bakeOrientation(decoded);
}

bool _hasMeaningfulTransparency(img.Image image) {
  if (!image.hasAlpha) return false;
  final threshold = image.maxChannelValue * (250 / 255);
  for (final pixel in image) {
    if (pixel.a < threshold) return true;
  }
  return false;
}
