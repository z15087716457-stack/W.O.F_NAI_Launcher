import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../../../../core/utils/justified_layout.dart';
import '../../../../data/services/gallery/gallery_group_mode.dart';
import '../../../../data/services/gallery/gallery_view_mode.dart';
import '../../../../data/services/gallery/unified_gallery_service.dart'
    show GalleryTimelineEntry;

const double galleryTimelineGap = 4;
const double galleryTimelineLeftPadding = 16;
const double galleryTimelineRightPadding = 56;
const double galleryTimelineHeaderHeight = 44;

/// Shared buffered visible-window policy for the main and resource galleries.
class GalleryTimelineWindow {
  double top = 0, bottom = 0;
  bool needsUpdate(double offset, double viewport) =>
      offset - viewport * .5 < top || offset + viewport * 1.5 > bottom;
  void reset(double offset, double viewport) {
    final height = math.max(viewport, 400.0);
    top = offset - height * 1.25;
    bottom = offset + height * 2.25;
  }
}

/// 连续画廊中的一个分组（按天/月；不分组时只有一个无日期分组）。
class GalleryTimelineSection {
  const GalleryTimelineSection({
    required this.start,
    required this.end,
    required this.date,
    required this.headerTop,
    required this.bottom,
    this.paths,
  });

  /// 起始条目索引（含）
  final int start;

  /// 结束条目索引（不含）
  final int end;

  /// 分组日期（按天为当天零点，按月为当月 1 日）；不分组为 null
  final DateTime? date;

  /// 分组标题顶部（内容坐标）
  final double headerTop;

  /// 分组内容底部（内容坐标，不含分组间距）
  final double bottom;

  final List<String>? paths;
  int get count => paths?.length ?? end - start;
  bool get hasHeader => date != null;
  bool contains(int index) => index >= start && index < end;
}

/// 整个数据集的排版结果：每个条目的矩形、分组与总高度。
///
/// 坐标以滚动内容左上角为原点（已含左右内边距）。查询可见区域走
/// 按顶边排序的索引二分，整库四五万张也只遍历可见附近的条目。
class GalleryTimelineLayout {
  GalleryTimelineLayout._({
    required this.tiles,
    required this.sections,
    required this.width,
    required this.extent,
    required this.headerHeight,
    required Int32List byTop,
    required double maxTileHeight,
  }) : _byTop = byTop,
       _maxTileHeight = maxTileHeight;

  /// 子类构造（用于分段虚拟合成布局，避免全库拷贝与排序）。
  GalleryTimelineLayout.protected({
    required this.tiles,
    required this.sections,
    required this.width,
    required this.extent,
    required this.headerHeight,
  }) : _byTop = Int32List(0),
       _maxTileHeight = 0;

  static final empty = GalleryTimelineLayout._(
    tiles: const [],
    sections: const [],
    width: 0,
    extent: 0,
    headerHeight: 0,
    byTop: Int32List(0),
    maxTileHeight: 0,
  );

  final List<Rect> tiles;
  final List<GalleryTimelineSection> sections;
  final double width;
  final double extent;
  final double headerHeight;
  final Int32List _byTop;
  final double _maxTileHeight;

  bool get isEmpty => tiles.isEmpty;

  /// Replace compound slots with their individual, windowable image tiles.
  GalleryTimelineLayout withTiles(
    List<Rect> images,
    List<GalleryTimelineSection> dates,
  ) {
    final order = List.generate(images.length, (i) => i);
    // When the rows already follow reading order, keep the linear pass.
    var ordered = true;
    for (var i = 1; i < images.length; i++) {
      if (images[i].top < images[i - 1].top) {
        ordered = false;
        break;
      }
    }
    if (!ordered) {
      order.sort((a, b) {
        final y = images[a].top.compareTo(images[b].top);
        return y == 0 ? a.compareTo(b) : y;
      });
    }
    return GalleryTimelineLayout._(
      tiles: images,
      sections: dates,
      width: width,
      extent: extent,
      headerHeight: headerHeight,
      byTop: Int32List.fromList(order),
      maxTileHeight: images.fold<double>(0, (h, r) => math.max(h, r.height)),
    );
  }

  double? offsetToReveal(int index, double offset, double viewport) {
    if (index < 0 || index >= tiles.length) return null;
    final top = tiles[index].top - headerHeight - 8;
    final bottom = tiles[index].bottom + 8;
    if (top < offset) return top;
    if (bottom > offset + viewport) return bottom - viewport;
    return null;
  }

  /// 与 [top, bottom) 相交的条目索引（按顶边升序）。
  List<int> indicesIn(double top, double bottom) {
    if (tiles.isEmpty || bottom <= top) return const [];
    final from = top - _maxTileHeight;
    var low = 0;
    var high = _byTop.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (tiles[_byTop[mid]].top < from) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final result = <int>[];
    for (var i = low; i < _byTop.length; i++) {
      final index = _byTop[i];
      final rect = tiles[index];
      if (rect.top >= bottom) break;
      if (rect.bottom > top) result.add(index);
    }
    return result;
  }

  /// 与 [top, bottom) 相交且原索引位于 [minIndex, maxIndex) 的条目索引（按顶边升序）。
  void collectIndicesInRange(
    double top,
    double bottom,
    int minIndex,
    int maxIndex,
    int displayOffset,
    List<int> out,
  ) {
    if (tiles.isEmpty || bottom <= top || minIndex >= maxIndex) return;
    final from = top - _maxTileHeight;
    var low = 0;
    var high = _byTop.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (tiles[_byTop[mid]].top < from) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    for (var i = low; i < _byTop.length; i++) {
      final index = _byTop[i];
      final rect = tiles[index];
      if (rect.top >= bottom) break;
      if (index >= minIndex && index < maxIndex && rect.bottom > top) {
        out.add(displayOffset + (index - minIndex));
      }
    }
  }

  /// 指定纵坐标所在分组（标题区也算该分组）；空布局返回 -1。
  int sectionIndexAt(double y) {
    if (sections.isEmpty) return -1;
    var low = 0;
    var high = sections.length - 1;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      if (sections[mid].headerTop <= y) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return low;
  }

  /// 条目所在分组索引；越界返回 -1。
  int sectionIndexOf(int index) {
    if (index < 0 || index >= tiles.length) return -1;
    var low = 0;
    var high = sections.length - 1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      final section = sections[mid];
      if (index < section.start) {
        high = mid - 1;
      } else if (index >= section.end) {
        low = mid + 1;
      } else {
        return mid;
      }
    }
    return -1;
  }

  /// 命中测试：内容坐标下的条目索引（落在间隙或标题上返回 null）。
  int? indexAt(Offset position) {
    for (final index in indicesIn(position.dy, position.dy + 1)) {
      if (tiles[index].contains(position)) return index;
    }
    return null;
  }
}

/// 分组键：按天取当天零点，按月取当月 1 日。
DateTime galleryGroupDate(DateTime time, GalleryGroupMode mode) =>
    switch (mode) {
      GalleryGroupMode.month => DateTime(time.year, time.month),
      _ => DateTime(time.year, time.month, time.day),
    };

/// 找出与 [entries[start]] 属于同一日期分组的结束索引（不含）。
///
/// 在 Windows 上构造本地 [DateTime] 会触发昂贵的系统时区转换；
/// 每个分组仅构造起止零点一次，循环内只比较 64 位整数时间戳。
int _findGalleryGroupEnd(
  List<GalleryTimelineEntry> entries,
  int start,
  GalleryGroupMode mode,
  DateTime date,
) {
  final first = entries[start].modifiedAt;
  final isUtc = first.isUtc;
  final minDate = isUtc
      ? (mode == GalleryGroupMode.month
            ? DateTime.utc(date.year, date.month)
            : DateTime.utc(date.year, date.month, date.day))
      : date;
  final nextDate = isUtc
      ? (mode == GalleryGroupMode.month
            ? DateTime.utc(date.year, date.month + 1)
            : DateTime.utc(date.year, date.month, date.day + 1))
      : (mode == GalleryGroupMode.month
            ? DateTime(date.year, date.month + 1)
            : DateTime(date.year, date.month, date.day + 1));
  final minMs = minDate.millisecondsSinceEpoch;
  final maxMs = nextDate.millisecondsSinceEpoch;
  var end = start + 1;
  while (end < entries.length) {
    final t = entries[end].modifiedAt;
    if (t.isUtc == isUtc) {
      final ms = t.millisecondsSinceEpoch;
      if (ms < minMs || ms >= maxMs) break;
    } else if (galleryGroupDate(t, mode) != date) {
      break;
    }
    end++;
  }
  return end;
}

/// 单分组排版结果，供整库排版与堆叠增量局部重排复用。
({double bottom, double maxTileHeight, bool monotonic})
layoutGalleryTimelineSection({
  required int start,
  required int end,
  required double top,
  required Float64List aspects,
  required List<Rect> tiles,
  required int tileIndexOffset,
  required GalleryViewMode viewMode,
  required double contentWidth,
  required double tileSize,
  required double gap,
  required double leftPadding,
  Map<int, int> spans = const {},
  Map<int, double Function(double)> afterRow = const {},
}) {
  var maxTileHeight = 0.0;
  var monotonic = true;

  void place(int index, double left, double tileTop, double w, double h) {
    tiles[index - tileIndexOffset] = Rect.fromLTWH(
      leftPadding + left,
      tileTop,
      w,
      h,
    );
    if (h > maxTileHeight) maxTileHeight = h;
  }

  double bottom;
  switch (viewMode) {
    case GalleryViewMode.justified:
      final rows = computeJustifiedRows(
        aspectRatios: Float64List.sublistView(aspects, start, end),
        availableWidth: contentWidth,
        targetHeight: tileSize,
        spacing: gap,
      );
      var rowTop = top;
      for (final row in rows) {
        var x = 0.0;
        for (var k = row.start; k < row.end; k++) {
          final index = start + k;
          // 满行最后一张吸收舍入误差，右缘与内容区精确对齐
          final w = row.filled && k == row.end - 1
              ? contentWidth - x
              : row.height * aspects[index];
          place(index, x, rowTop, w, row.height);
          x += w + gap;
        }
        rowTop += row.height;
        if (afterRow.isNotEmpty) {
          for (var k = row.start; k < row.end; k++) {
            rowTop = afterRow[start + k]?.call(rowTop) ?? rowTop;
          }
        }
        rowTop += gap;
      }
      bottom = rowTop - gap;
    case GalleryViewMode.grid:
      final columns = math.max(
        1,
        ((contentWidth + gap) / (tileSize + gap)).floor(),
      );
      final cell = (contentWidth - gap * (columns - 1)) / columns;
      var rowTop = top;
      var column = 0;
      var rowStart = start;
      for (var i = start; i < end; i++) {
        final span = spans[i] ?? 1;
        place(
          i,
          column * (cell + gap),
          rowTop,
          span * (cell + gap) - gap,
          cell,
        );
        column += span;
        if (i + 1 == end || column + (spans[i + 1] ?? 1) > columns) {
          rowTop += cell;
          if (afterRow.isNotEmpty) {
            for (var j = rowStart; j <= i; j++) {
              rowTop = afterRow[j]?.call(rowTop) ?? rowTop;
            }
          }
          rowStart = i + 1;
          column = 0;
          rowTop += gap;
        }
      }
      bottom = rowTop - gap;
    case GalleryViewMode.masonry:
      monotonic = false;
      final columns = math.max(
        1,
        ((contentWidth + gap) / (tileSize + gap)).floor(),
      );
      final columnWidth = (contentWidth - gap * (columns - 1)) / columns;
      final heights = List<double>.filled(columns, top);
      // Finish filling the cover's row before reserving the full-width
      // panel. Otherwise opening the leftmost cover empties every other
      // column even when the following cards fit above the panel.
      final pending = <double Function(double)>[];
      var coverTop = top;
      void flushPanels() {
        if (pending.isEmpty) return;
        var panelBottom = heights.reduce(math.max) - gap;
        for (final insert in pending) {
          panelBottom = insert(panelBottom);
        }
        heights.fillRange(0, columns, panelBottom + gap);
        pending.clear();
      }
      for (var i = start; i < end; i++) {
        final span = spans[i] ?? 1;
        var shortest = 0;
        var y = double.infinity;
        for (var c = 0; c <= columns - span; c++) {
          var level = heights[c];
          for (var j = 1; j < span; j++) {
            level = math.max(level, heights[c + j]);
          }
          if (level < y) {
            shortest = c;
            y = level;
          }
        }
        final w = span * (columnWidth + gap) - gap;
        final h = w / aspects[i];
        if (pending.isNotEmpty &&
            y > coverTop &&
            y + h + gap > heights.reduce(math.max)) {
          flushPanels();
          shortest = 0;
          y = heights.first;
        }
        place(i, shortest * (columnWidth + gap), y, w, h);
        heights.fillRange(shortest, shortest + span, y + h + gap);
        if (afterRow[i] case final insert?) {
          pending.add(insert);
          coverTop = y;
        }
      }
      flushPanels();
      bottom = heights.reduce(math.max) - gap;
  }
  return (bottom: bottom, maxTileHeight: maxTileHeight, monotonic: monotonic);
}

/// 计算整个数据集的排版。
///
/// - justified：每个分组独立做等高行断行（[computeJustifiedRows]），
///   [tileSize] 为目标行高，分组末行不拉满；
/// - grid：方格，列数由 [tileSize] 推导；
/// - masonry：瀑布流，列宽由 [tileSize] 推导，按最短列放置。
GalleryTimelineLayout computeGalleryTimelineLayout({
  required List<GalleryTimelineEntry> entries,
  required GalleryViewMode viewMode,
  required GalleryGroupMode groupMode,
  required double width,
  required double tileSize,
  double gap = 4,
  double leftPadding = 16,
  double rightPadding = 16,
  double headerHeight = 44,
  double sectionSpacing = 12,
  double topPadding = 4,
  double bottomPadding = 32,
  Map<int, double> combinedAspects = const {},
  Map<int, int> spans = const {},
  Map<int, double Function(double)> afterRow = const {},
}) {
  final contentWidth = width - leftPadding - rightPadding;
  if (entries.isEmpty || contentWidth <= 0) return GalleryTimelineLayout.empty;

  final tiles = List<Rect>.filled(entries.length, Rect.zero);
  final sections = <GalleryTimelineSection>[];
  final grouped = groupMode != GalleryGroupMode.none;
  var y = grouped ? 0.0 : topPadding;
  var maxTileHeight = 0.0;
  var monotonic = true;

  final aspects = Float64List(entries.length);
  for (var i = 0; i < entries.length; i++) {
    final ratio = entries[i].aspectRatio ?? 1.0;
    aspects[i] = combinedAspects[i] ?? ratio.clamp(0.2, 5.0).toDouble();
  }

  var start = 0;
  while (start < entries.length) {
    var end = entries.length;
    DateTime? date;
    if (grouped) {
      date = galleryGroupDate(entries[start].modifiedAt, groupMode);
      end = _findGalleryGroupEnd(entries, start, groupMode, date);
    }
    final headerTop = y;
    final contentTop = grouped ? y + headerHeight : y;
    final result = layoutGalleryTimelineSection(
      start: start,
      end: end,
      top: contentTop,
      aspects: aspects,
      tiles: tiles,
      tileIndexOffset: 0,
      viewMode: viewMode,
      contentWidth: contentWidth,
      tileSize: tileSize,
      gap: gap,
      leftPadding: leftPadding,
      spans: spans,
      afterRow: afterRow,
    );
    if (result.maxTileHeight > maxTileHeight) {
      maxTileHeight = result.maxTileHeight;
    }
    if (!result.monotonic) monotonic = false;
    sections.add(
      GalleryTimelineSection(
        start: start,
        end: end,
        date: date,
        headerTop: headerTop,
        bottom: result.bottom,
      ),
    );
    y = result.bottom + sectionSpacing;
    start = end;
  }

  final byTop = Int32List.fromList(List<int>.generate(tiles.length, (i) => i));
  if (!monotonic) {
    final sorted = byTop.toList()
      ..sort((a, b) {
        final cmp = tiles[a].top.compareTo(tiles[b].top);
        return cmp != 0 ? cmp : a.compareTo(b);
      });
    byTop.setAll(0, sorted);
  }

  return GalleryTimelineLayout._(
    tiles: tiles,
    sections: sections,
    width: width,
    extent: y - sectionSpacing + bottomPadding,
    headerHeight: grouped ? headerHeight : 0,
    byTop: byTop,
    maxTileHeight: maxTileHeight,
  );
}
