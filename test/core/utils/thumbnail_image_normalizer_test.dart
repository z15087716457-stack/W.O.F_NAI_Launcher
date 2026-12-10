import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/utils/thumbnail_image_normalizer.dart';

void main() {
  group('normalizeThumbnailImageToPng', () {
    test('将 BMP 图像转换为 PNG', () {
      final source = img.Image(width: 2, height: 1)
        ..setPixelRgba(0, 0, 255, 0, 0, 255)
        ..setPixelRgba(1, 0, 0, 255, 0, 255);
      final bmpBytes = Uint8List.fromList(img.encodeBmp(source));

      final normalized = normalizeThumbnailImageToPng(bmpBytes);
      final decoded = img.decodePng(normalized);

      expect(decoded, isNotNull);
      expect(decoded!.width, 2);
      expect(decoded.height, 1);
      expect(decoded.getPixel(0, 0).r, 255);
      expect(decoded.getPixel(1, 0).g, 255);
    });

    test('将 WebP 图像转换为 PNG', () {
      final webpBytes = base64Decode(
        'UklGRhoAAABXRUJQVlA4TA0AAAAvAAAAEAcQERGIiP4HAA==',
      );

      final normalized = normalizeThumbnailImageToPng(webpBytes);
      final decoded = img.decodePng(normalized);

      expect(decoded, isNotNull);
      expect(decoded!.width, 1);
      expect(decoded.height, 1);
    });

    test('拒绝无法解码的数据', () {
      expect(
        () => normalizeThumbnailImageToPng(Uint8List.fromList([1, 2, 3])),
        throwsFormatException,
      );
    });
  });

  group('normalizeBlockThumbnailImage', () {
    test('超长边不透明横图等比缩放并压缩为 JPEG', () {
      // 模拟真实插画的连续色彩渐变，验证压缩后体积显著低于原尺寸无损 PNG。
      final source = img.Image(width: 2400, height: 1600);
      for (var y = 0; y < source.height; y++) {
        final g = (y * 255) ~/ source.height;
        for (var x = 0; x < source.width; x++) {
          final r = (x * 255) ~/ source.width;
          final b = ((x + y) * 127) ~/ (source.width + source.height) + 60;
          source.setPixelRgb(x, y, r, g, b);
        }
      }
      final pngBytes = Uint8List.fromList(img.encodePng(source));

      final result = normalizeBlockThumbnailImage(pngBytes);
      final decoded = img.decodeJpg(result.bytes);

      expect(result.extension, '.jpg');
      expect(result.hasTransparency, isFalse);
      expect(result.width, blockThumbnailMaxLongEdge);
      expect(result.height, 800);
      expect(decoded, isNotNull);
      expect(decoded!.width, blockThumbnailMaxLongEdge);
      expect(decoded.height, 800);
      expect(result.bytes.length, lessThan(pngBytes.length));
    });

    test('超长边竖图按高度限制等比缩放', () {
      final source = img.Image(width: 1000, height: 2000);
      final pngBytes = Uint8List.fromList(img.encodePng(source));

      final result = normalizeBlockThumbnailImage(pngBytes, maxLongEdge: 1200);

      expect(result.extension, '.jpg');
      expect(result.width, 600);
      expect(result.height, 1200);
    });

    test('未超长边的不透明小图不放大并存为 JPEG', () async {
      final source = img.Image(width: 400, height: 300, numChannels: 4);
      // 全部不透明（alpha=255）的 RGBA 图也应按不透明图处理为 JPEG。
      img.fill(source, color: img.ColorRgba8(40, 120, 200, 255));
      final pngBytes = Uint8List.fromList(img.encodePng(source));

      final result = await normalizeBlockThumbnailImageAsync(pngBytes);

      expect(result.extension, '.jpg');
      expect(result.hasTransparency, isFalse);
      expect(result.width, 400);
      expect(result.height, 300);
      expect(img.decodeJpg(result.bytes), isNotNull);
    });

    test('包含真实透明像素的图保留透明通道并存为 PNG', () {
      final source = img.Image(width: 1600, height: 800, numChannels: 4);
      img.fill(source, color: img.ColorRgba8(20, 40, 60, 255));
      source.setPixelRgba(10, 10, 0, 0, 0, 0);
      final pngBytes = Uint8List.fromList(img.encodePng(source));

      final result = normalizeBlockThumbnailImage(pngBytes, maxLongEdge: 800);
      final decoded = img.decodePng(result.bytes);

      expect(result.extension, '.png');
      expect(result.hasTransparency, isTrue);
      expect(result.width, 800);
      expect(result.height, 400);
      expect(decoded, isNotNull);
      expect(decoded!.hasAlpha, isTrue);
    });

    test('拒绝无法解码的数据', () {
      expect(
        () => normalizeBlockThumbnailImage(Uint8List.fromList([1, 2, 3])),
        throwsFormatException,
      );
    });
  });

  test('文件选择器包含扩展格式', () {
    expect(
      supportedThumbnailImageExtensions,
      containsAll(<String>[
        'jpe',
        'jfif',
        'webp',
        'gif',
        'bmp',
        'tif',
        'tiff',
        'tga',
        'ico',
      ]),
    );
  });
}
