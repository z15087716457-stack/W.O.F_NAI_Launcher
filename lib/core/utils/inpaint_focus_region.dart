import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;
import 'dart:isolate';
import 'package:image/image.dart' as img;

import 'nai_resolution_adapter.dart';

/// Source-pixel coordinates; the website stores the same rectangle on its
/// eight-pixel mask grid. Context is excluded from repainting, not from the crop.
class InpaintFocusRegion {
  const InpaintFocusRegion({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.context = 96,
  });
  final int x, y, width, height, context;
  Rect get rect => Rect.fromLTWH(
    x.toDouble(),
    y.toDouble(),
    width.toDouble(),
    height.toDouble(),
  );
  factory InpaintFocusRegion.fromRect(Rect rect, {required int context}) {
    final left = (rect.left / 8).round() * 8;
    final top = (rect.top / 8).round() * 8;
    return InpaintFocusRegion(
      x: left,
      y: top,
      width: math.max(8, (rect.right / 8).round() * 8 - left),
      height: math.max(8, (rect.bottom / 8).round() * 8 - top),
      context: context,
    );
  }
  InpaintFocusRegion clamped(int sourceWidth, int sourceHeight) {
    final left = x.clamp(0, math.max(0, sourceWidth - 8)).toInt();
    final top = y.clamp(0, math.max(0, sourceHeight - 8)).toInt();
    return InpaintFocusRegion(
      x: left,
      y: top,
      width: width.clamp(8, sourceWidth - left).toInt(),
      height: height.clamp(8, sourceHeight - top).toInt(),
      context: context,
    );
  }

  ({int width, int height}) get requestSize {
    // Keep the crop in source pixels. Only the upload follows the 64px grid.
    const pixels = 1048576;
    const limit = NaiResolutionAdapter.officialMaxPixels;
    final area = width * height;
    final scale = area < pixels * 0.8
        ? math.sqrt(pixels / area)
        : area > limit
        ? math.sqrt(limit / area)
        : 1.0;
    // A very thin selection still needs a 64px short edge.
    int align(int side) =>
        ((side * scale).floor() ~/ 64 * 64).clamp(64, limit ~/ 64);
    return (width: align(width), height: align(height));
  }

  /// Clips a deflated focus interior to source pixel bounds, matching
  /// [applyToBinaryMask]. Returns null when no repaintable pixels remain.
  static Rect? clipInteriorRect(
    Rect? inner,
    int sourceWidth,
    int sourceHeight,
  ) {
    if (inner == null || inner.isEmpty) return null;
    final left = inner.left.ceil().clamp(0, sourceWidth);
    final right = inner.right.ceil().clamp(left, sourceWidth);
    final top = inner.top.ceil().clamp(0, sourceHeight);
    final bottom = inner.bottom.ceil().clamp(top, sourceHeight);
    if (left >= right || top >= bottom) return null;
    return Rect.fromLTRB(
      left.toDouble(),
      top.toDouble(),
      right.toDouble(),
      bottom.toDouble(),
    );
  }

  Rect? clipInterior(int sourceWidth, int sourceHeight) => clipInteriorRect(
    rect.deflate(context.toDouble()),
    sourceWidth,
    sourceHeight,
  );

  bool isInteriorEmpty(int sourceWidth, int sourceHeight) =>
      clipInterior(sourceWidth, sourceHeight) == null;

  /// Maps this region from a working canvas into a resized target canvas,
  /// aligned to the 8-pixel mask grid. Returns `this` when dimensions match.
  InpaintFocusRegion scaledTo({
    required int fromWidth,
    required int fromHeight,
    required int toWidth,
    required int toHeight,
  }) {
    if (fromWidth <= 0 ||
        fromHeight <= 0 ||
        (fromWidth == toWidth && fromHeight == toHeight)) {
      return this;
    }
    final scaleX = toWidth / fromWidth;
    final scaleY = toHeight / fromHeight;
    return InpaintFocusRegion.fromRect(
      Rect.fromLTRB(
        x * scaleX,
        y * scaleY,
        (x + width) * scaleX,
        (y + height) * scaleY,
      ),
      context: (context * math.min(scaleX, scaleY)).round(),
    ).clamped(toWidth, toHeight);
  }

  /// Clips coverage to the focus interior. An empty interior mask means repaint
  /// the whole interior, exactly as the website's Save operation does.
  void applyToBinaryMask(Uint8List mask, int sourceWidth, int sourceHeight) {
    final clipped = clipInterior(sourceWidth, sourceHeight);
    if (clipped == null) {
      mask.fillRange(0, mask.length, 0);
      return;
    }
    final left = clipped.left.toInt();
    final right = clipped.right.toInt();
    final top = clipped.top.toInt();
    final bottom = clipped.bottom.toInt();
    mask.fillRange(0, top * sourceWidth, 0);
    mask.fillRange(bottom * sourceWidth, mask.length, 0);
    var hasCoverage = false;
    for (var y = top; y < bottom; y++) {
      final offset = y * sourceWidth;
      mask.fillRange(offset, offset + left, 0);
      mask.fillRange(offset + right, offset + sourceWidth, 0);
      if (!hasCoverage) {
        for (var x = left; x < right; x++) {
          if (mask[offset + x] != 0) {
            hasCoverage = true;
            break;
          }
        }
      }
    }
    if (!hasCoverage) {
      for (var y = top; y < bottom; y++) {
        mask.fillRange(y * sourceWidth + left, y * sourceWidth + right, 1);
      }
    }
  }

  Future<Uint8List> cropBytes(Uint8List bytes) {
    final left = x, top = y, w = width, h = height;
    return Isolate.run(() {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) throw StateError('Invalid focused inpaint image');
      return Uint8List.fromList(
        img.encodePng(
          img.copyCrop(decoded, x: left, y: top, width: w, height: h),
          level: 9,
        ),
      );
    });
  }
}
