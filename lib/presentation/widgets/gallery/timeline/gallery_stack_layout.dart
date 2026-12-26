import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../../../../core/utils/gallery_path_utils.dart';
import '../../../../data/services/gallery/gallery_group_mode.dart';
import '../../../../data/services/gallery/gallery_view_mode.dart';
import '../../../../data/services/gallery/unified_gallery_service.dart'
    show GalleryTimelineEntry;
import '../../../providers/gallery_stacks_provider.dart';
import '../../../providers/local_gallery_provider.dart';
import 'gallery_timeline_layout.dart';

/// 封面底边与抽屉连接带之间的微间隙（保证封面 1px 描边不被压住，视觉总桥接 22px）。
const stackPanelTopGap = 2.0;

/// 连接带高度：容纳像素滴落、顶部两小横、倒三角锚标及右上角微操作按钮。
const stackJunctionHeight = 20.0;

/// 抽屉内部四边留白。
const stackDrawerPaddingX = 10.0;
const stackDrawerPaddingTop = 8.0;
const stackDrawerPaddingBottom = 10.0;

/// 紧凑单行抽屉的最小宽度，为连接带与右上角微按钮留出舒适空间。
const stackDrawerMinWidth = 224.0;

/// 抽屉成员区域顶边相对抽屉 `bounds.top` 的偏移量。
const stackDrawerContentOffset = stackJunctionHeight + stackDrawerPaddingTop;

/// 多行大组滚过封面后浮现的极简吸顶条高度。
const stackStickyBarHeight = 32.0;

/// 抽屉底部与下一行普通图片之间的附加呼吸间距。
const stackPanelGap = 4.0;

class StackFrame {
  StackFrame(
    this.group,
    this.bounds,
    this.first,
    this.last, {
    required this.anchorRelX,
    required this.compact,
    this.coverIndex = -1,
    Rect? fullBounds,
  }) : fullBounds = fullBounds ?? bounds;

  final GalleryStack group;
  final Rect bounds;
  final Rect fullBounds;

  /// 封面中心横坐标相对 `bounds.left` 的偏移，用于精确锚定像素连接效。
  final double anchorRelX;

  /// 单行未撑满时采用封面正下方居中紧凑抽屉；满行或多行自动铺满整行。
  final bool compact;
  final int first, last;
  final int coverIndex;
}

typedef StackPanelMetrics = ({
  GalleryTimelineLayout layout,
  double drawerWidth,
  double tilesInsetX,
  bool compact,
  double firstRowHeight,
  double fullHeight,
});

/// 折叠态基准排版缓存：与 `open` 无关，仅在数据集、视图模式、宽度或分组变化时重建。
///
/// 所有图组统一走下侧抽屉展开：等高行/方格全程 O(1) 虚拟切片，零全库重排与断行跳图；
/// 瀑布流仅重排受影响的单个日期分组并复用其余分组。
class GalleryStackBase {
  GalleryStackBase._({
    required this.source,
    required this.width,
    required this.contentWidth,
    required this.viewMode,
    required this.groupMode,
    required this.tileSize,
    required this.gap,
    required this.slots,
    required this.slotStacks,
    required this.slotByGroupId,
    required this.sectionByGroupId,
    required this.slotByPathKey,
    required this.slotAspects,
    required this.baseLayout,
    required this.sectionPaths,
    required this.collapsed,
  });

  final List<GalleryTimelineEntry> source;
  final double width;
  final double contentWidth;
  final GalleryViewMode viewMode;
  final GalleryGroupMode groupMode;
  final double tileSize;
  final double gap;
  final List<GalleryTimelineEntry> slots;
  final Map<int, GalleryStack> slotStacks;
  final Map<String, int> slotByGroupId;
  final Map<String, int> sectionByGroupId;
  final Map<String, int> slotByPathKey;
  final Float64List slotAspects;
  final GalleryTimelineLayout baseLayout;
  final List<List<String>> sectionPaths;
  final GalleryStackLayout collapsed;

  final Map<String, StackPanelMetrics> _panelCache = {};

  bool get hasStacks => slotStacks.isNotEmpty && !baseLayout.isEmpty;

  /// 所在分组的折叠槽位数（用于评估瀑布流无分组超大单段动画成本）。
  int sectionSlotCountFor(String groupId) {
    final secIdx = sectionByGroupId[groupId];
    if (secIdx == null) return 0;
    final sec = baseLayout.sections[secIdx];
    return sec.end - sec.start;
  }

  StackPanelMetrics panelMetrics(GalleryStack group) =>
      _panelCache.putIfAbsent(group.id, () {
        final padX = math.min(stackDrawerPaddingX, contentWidth * 0.15);
        final innerMaxWidth = math.max(1.0, contentWidth - padX * 2);
        final sub = computeGalleryTimelineLayout(
          entries: group.members,
          viewMode: viewMode,
          groupMode: GalleryGroupMode.none,
          width: innerMaxWidth,
          tileSize: tileSize,
          gap: gap,
          leftPadding: 0,
          rightPadding: 0,
          topPadding: 0,
          bottomPadding: 0,
        );

        var singleRow = false;
        var rowWidth = innerMaxWidth;
        if (sub.tiles.isNotEmpty && sub.tiles.length <= 24) {
          final firstTop = sub.tiles.first.top;
          singleRow = sub.tiles.every((t) => (t.top - firstTop).abs() < 0.5);
          if (singleRow) {
            var minLeft = double.infinity;
            var maxRight = 0.0;
            for (final r in sub.tiles) {
              if (r.left < minLeft) minLeft = r.left;
              if (r.right > maxRight) maxRight = r.right;
            }
            rowWidth = (maxRight - minLeft).clamp(0.0, innerMaxWidth);
          }
        }

        final compact = singleRow && rowWidth + padX * 2 < contentWidth - 12.0;
        final drawerWidth = compact
            ? (rowWidth + padX * 2)
                  .clamp(
                    math.min(stackDrawerMinWidth, contentWidth),
                    contentWidth,
                  )
                  .toDouble()
            : contentWidth;
        final tilesInsetX = compact
            ? ((drawerWidth - rowWidth) / 2)
                  .clamp(0.0, math.max(0.0, drawerWidth - rowWidth))
                  .toDouble()
            : padX;
        var firstRowHeight = tileSize;
        if (sub.tiles.isNotEmpty) {
          final firstTop = sub.tiles.first.top;
          firstRowHeight = 0.0;
          for (var i = 0; i < sub.tiles.length && i < 32; i++) {
            final t = sub.tiles[i];
            if ((t.top - firstTop).abs() >= 0.5) break;
            if (t.bottom > firstRowHeight) firstRowHeight = t.bottom;
          }
          if (firstRowHeight <= 0) firstRowHeight = sub.tiles.first.bottom;
        }
        final fullHeight =
            stackJunctionHeight +
            stackDrawerPaddingTop +
            sub.extent +
            stackDrawerPaddingBottom;
        return (
          layout: sub,
          drawerWidth: drawerWidth,
          tilesInsetX: tilesInsetX,
          compact: compact,
          firstRowHeight: firstRowHeight,
          fullHeight: fullHeight,
        );
      });

  ({double drawerLeft, double anchorRelX}) _horizontalPlacement(
    StackPanelMetrics metrics,
    Rect coverRect,
  ) {
    final maxLeft =
        galleryTimelineLeftPadding +
        math.max(0.0, contentWidth - metrics.drawerWidth);
    final drawerLeft = metrics.compact
        ? (coverRect.center.dx - metrics.drawerWidth / 2).clamp(
            galleryTimelineLeftPadding,
            maxLeft,
          )
        : galleryTimelineLeftPadding;
    final edgeGuard = math.min(22.0, metrics.drawerWidth / 2);
    final anchorRelX = (coverRect.center.dx - drawerLeft)
        .clamp(edgeGuard, math.max(edgeGuard, metrics.drawerWidth - edgeGuard))
        .toDouble();
    return (drawerLeft: drawerLeft, anchorRelX: anchorRelX);
  }

  static GalleryStackBase build({
    required LocalGalleryState state,
    required double width,
    required GalleryStackBook book,
    required Map<String, GalleryStack> groups,
  }) {
    const left = galleryTimelineLeftPadding,
        right = galleryTimelineRightPadding;
    final contentWidth = width - left - right;
    final mode = state.viewMode;
    final groupMode = state.effectiveGroupMode;
    final h = state.columnWidth;
    final source = state.timeline.entries;
    final slots = groups.isEmpty ? source : <GalleryTimelineEntry>[];
    final slotStacks = <int, GalleryStack>{};
    final slotByGroupId = <String, int>{};
    final slotByPathKey = <String, int>{};
    const stackGap = 6.0;

    if (groups.isNotEmpty && contentWidth > 0) {
      final seen = <String>{};
      final timeAnchored =
          state.isTimeSorted &&
          !state.timeline.semanticRanked &&
          state.browseScope != GalleryBrowseScope.recent;
      for (final e in source) {
        final pathKey = galleryFilePathKey(e.path);
        final groupId = book.ids[pathKey];
        final group = groupId == null ? null : groups[groupId];
        if (group == null) {
          final slotIndex = slots.length;
          slotByPathKey[pathKey] = slotIndex;
          slots.add(e);
          continue;
        }
        // Time view: anchor at the newest match even if an older cover is pinned.
        if (timeAnchored && e != group.newest) {
          continue;
        }
        if (!seen.add(group.id)) continue;
        final slotIndex = slots.length;
        final cover = group.cover;
        slotStacks[slotIndex] = group;
        slotByGroupId[group.id] = slotIndex;
        for (final path in group.paths) {
          slotByPathKey[galleryFilePathKey(path)] = slotIndex;
        }
        slots.add(
          GalleryTimelineEntry(
            path: cover.path,
            modifiedAt: e.modifiedAt,
            width: cover.width,
            height: cover.height,
            size: cover.size,
          ),
        );
      }
    }

    final gap = slotStacks.isEmpty ? galleryTimelineGap : stackGap;
    final rawLayout = computeGalleryTimelineLayout(
      entries: slots,
      viewMode: mode,
      groupMode: groupMode,
      width: width,
      tileSize: h,
      leftPadding: left,
      rightPadding: right,
      headerHeight: galleryTimelineHeaderHeight,
      gap: gap,
    );

    if (slotStacks.isEmpty || rawLayout.isEmpty) {
      final collapsed = GalleryStackLayout._(
        entries: source,
        layout: rawLayout,
        covers: const {},
        frames: const {},
        panelFrames: const [],
        lookupIndex: (path, src) => src.indexOfPath(path),
      );
      return GalleryStackBase._(
        source: source,
        width: width,
        contentWidth: contentWidth,
        viewMode: mode,
        groupMode: groupMode,
        tileSize: h,
        gap: gap,
        slots: slots,
        slotStacks: const {},
        slotByGroupId: const {},
        sectionByGroupId: const {},
        slotByPathKey: const {},
        slotAspects: Float64List(0),
        baseLayout: rawLayout,
        sectionPaths: const [],
        collapsed: collapsed,
      );
    }

    final slotAspects = Float64List(slots.length);
    for (var i = 0; i < slots.length; i++) {
      final ratio = slots[i].aspectRatio ?? 1.0;
      slotAspects[i] = ratio.clamp(0.2, 5.0).toDouble();
    }

    final sectionPaths = <List<String>>[];
    final sectionByGroupId = <String, int>{};
    final collapsedSections = <GalleryTimelineSection>[];
    for (var s = 0; s < rawLayout.sections.length; s++) {
      final sec = rawLayout.sections[s];
      final paths = <String>[];
      for (var i = sec.start; i < sec.end; i++) {
        final g = slotStacks[i];
        if (g == null) {
          paths.add(slots[i].path);
        } else {
          paths.addAll(g.paths);
          sectionByGroupId[g.id] = s;
        }
      }
      sectionPaths.add(paths);
      collapsedSections.add(
        GalleryTimelineSection(
          start: sec.start,
          end: sec.end,
          date: sec.date,
          headerTop: sec.headerTop,
          bottom: sec.bottom,
          paths: paths,
        ),
      );
    }

    final baseLayout = _CollapsedSectionLayout(rawLayout, collapsedSections);
    final collapsed = GalleryStackLayout._(
      entries: slots,
      layout: baseLayout,
      covers: slotStacks,
      frames: const {},
      panelFrames: const [],
      lookupIndex: (path, _) => slotByPathKey[galleryFilePathKey(path)] ?? -1,
    );

    return GalleryStackBase._(
      source: source,
      width: width,
      contentWidth: contentWidth,
      viewMode: mode,
      groupMode: groupMode,
      tileSize: h,
      gap: gap,
      slots: slots,
      slotStacks: slotStacks,
      slotByGroupId: slotByGroupId,
      sectionByGroupId: sectionByGroupId,
      slotByPathKey: slotByPathKey,
      slotAspects: slotAspects,
      baseLayout: baseLayout,
      sectionPaths: sectionPaths,
      collapsed: collapsed,
    );
  }

  /// 基于缓存的折叠态基准，增量投影当前展开集合 [open]。
  ///
  /// [drawerHeights] 可选指定每个下侧抽屉的当前动画可见高度（0..fullHeight）；
  /// 未提供时取完整展开高度。
  GalleryStackLayout resolve(
    Set<String> open, {
    Map<String, double>? drawerHeights,
  }) {
    if (!hasStacks || open.isEmpty) return collapsed;

    final active = <({int slot, GalleryStack group})>[];
    for (final id in open) {
      final slot = slotByGroupId[id];
      if (slot == null) continue;
      active.add((slot: slot, group: slotStacks[slot]!));
    }
    if (active.isEmpty) return collapsed;
    active.sort((a, b) => a.slot.compareTo(b.slot));

    // 等高行与方格视图全程走 O(1) 虚拟切片，零重排、零断行跳图
    if (viewMode == GalleryViewMode.justified ||
        viewMode == GalleryViewMode.grid) {
      return _resolveVirtualPanels(active, drawerHeights);
    }

    // 瀑布流仅重排受影响的日期分组，其余分组 O(1) 复用并平移
    return _resolveMasonrySections(active, drawerHeights);
  }

  GalleryStackLayout _resolveVirtualPanels(
    List<({int slot, GalleryStack group})> panels,
    Map<String, double>? drawerHeights,
  ) {
    final shifts = <_OpenShift>[];
    final frames = <String, StackFrame>{};
    final panelFrames = <StackFrame>[];
    final openMemberIndex = <String, int>{};

    final chunks = <_TileChunk>[];
    final sectionExtraBefore = <int, int>{};
    final sectionExtraInside = <int, int>{};
    final sectionDeltaBefore = <int, double>{};
    final sectionDeltaInside = <int, double>{};

    var cumulativeExtra = 0;
    var cumulativeDy = 0.0;
    var cursorSlot = 0;

    final baseTiles = baseLayout.tiles;
    final baseSections = baseLayout.sections;

    void addBaseChunk(int fromSlot, int toSlot, double dy) {
      if (fromSlot >= toSlot) return;
      final displayStart = fromSlot + cumulativeExtra;
      final count = toSlot - fromSlot;
      final minTop = baseTiles[fromSlot].top + dy;
      final lastSec = baseLayout.sectionIndexOf(toSlot - 1);
      final maxBottom =
          (lastSec >= 0 ? baseSections[lastSec].bottom : baseLayout.extent) +
          dy;
      chunks.add(
        _BaseSliceChunk(
          displayStart: displayStart,
          displayEnd: displayStart + count,
          base: baseLayout,
          baseStart: fromSlot,
          baseEnd: toSlot,
          dy: dy,
          minTop: minTop,
          maxBottom: maxBottom,
        ),
      );
    }

    var pIndex = 0;
    while (pIndex < panels.length) {
      final firstPanel = panels[pIndex];
      final firstSlot = firstPanel.slot;
      final secIdx = sectionByGroupId[firstPanel.group.id]!;
      final sec = baseSections[secIdx];
      final rowTop = baseTiles[firstSlot].top;
      final rowBottom = baseTiles[firstSlot].bottom;

      // 找出封面所在行的末尾槽位（justified/grid 同行所有卡片 top 相同）
      var rowEnd = firstSlot;
      while (rowEnd + 1 < sec.end &&
          (baseTiles[rowEnd + 1].top - rowTop).abs() < 0.01) {
        rowEnd++;
      }

      // 收集同一行内所有已打开的下侧抽屉
      final rowPanels = <({int slot, GalleryStack group})>[];
      while (pIndex < panels.length && panels[pIndex].slot <= rowEnd) {
        rowPanels.add(panels[pIndex]);
        pIndex++;
      }

      var panelCursorBottom = rowBottom + cumulativeDy;
      final rowDy = cumulativeDy;
      for (final item in rowPanels) {
        final s = item.slot;
        addBaseChunk(cursorSlot, s + 1, rowDy);
        final coverDisplayIndex = s + cumulativeExtra;
        final g = item.group;
        final cached = panelMetrics(g);
        final fullHeight = cached.fullHeight;
        final animHeight = drawerHeights == null
            ? fullHeight
            : (drawerHeights[g.id] ?? fullHeight).clamp(0.0, fullHeight);
        final gapScale = fullHeight > 0
            ? (animHeight / fullHeight).clamp(0.0, 1.0)
            : 1.0;
        final topGap = drawerHeights == null
            ? stackPanelTopGap
            : stackPanelTopGap * gapScale;
        final bottomGap = drawerHeights == null
            ? stackPanelGap
            : stackPanelGap * gapScale;
        final place = _horizontalPlacement(cached, baseTiles[s]);

        final fullBounds = Rect.fromLTWH(
          place.drawerLeft,
          panelCursorBottom + stackPanelTopGap,
          cached.drawerWidth,
          fullHeight,
        );
        final bounds = Rect.fromLTWH(
          place.drawerLeft,
          panelCursorBottom + topGap,
          cached.drawerWidth,
          animHeight,
        );
        panelCursorBottom = bounds.bottom + bottomGap;

        final slotTime = slots[s].modifiedAt;
        final memberEntries = [
          for (final e in g.members)
            GalleryTimelineEntry(
              path: e.path,
              modifiedAt: slotTime,
              width: e.width,
              height: e.height,
              size: e.size,
            ),
        ];
        final first = coverDisplayIndex + 1;
        final last = first + memberEntries.length - 1;
        for (var k = 0; k < memberEntries.length; k++) {
          openMemberIndex[galleryFilePathKey(memberEntries[k].path)] =
              first + k;
        }
        final frame = StackFrame(
          g,
          bounds,
          first,
          last,
          anchorRelX: place.anchorRelX,
          compact: cached.compact,
          coverIndex: coverDisplayIndex,
          fullBounds: fullBounds,
        );
        frames[g.id] = frame;
        panelFrames.add(frame);
        shifts.add(
          _OpenShift(
            slot: s,
            extra: memberEntries.length,
            group: g,
            members: memberEntries,
          ),
        );
        chunks.add(
          _PanelChunk(
            displayStart: first,
            displayEnd: last + 1,
            subLayout: cached.layout,
            contentLeft: bounds.left + cached.tilesInsetX,
            contentTop: bounds.top + stackDrawerContentOffset,
            clipBottom: bounds.bottom,
          ),
        );

        cumulativeExtra += memberEntries.length;
        sectionExtraInside[secIdx] =
            (sectionExtraInside[secIdx] ?? 0) + memberEntries.length;
        cursorSlot = s + 1;
      }

      // 封面所在行的剩余普通图（仍在 panel 上方，沿用 rowDy）
      addBaseChunk(cursorSlot, rowEnd + 1, rowDy);
      cursorSlot = rowEnd + 1;

      final addedDy = panelCursorBottom - (rowBottom + rowDy);
      cumulativeDy += addedDy;
      sectionDeltaInside[secIdx] = (sectionDeltaInside[secIdx] ?? 0) + addedDy;
    }

    addBaseChunk(cursorSlot, slots.length, cumulativeDy);

    var runningExtra = 0;
    var runningDy = 0.0;
    for (var s = 0; s < baseSections.length; s++) {
      sectionExtraBefore[s] = runningExtra;
      sectionDeltaBefore[s] = runningDy;
      runningExtra += sectionExtraInside[s] ?? 0;
      runningDy += sectionDeltaInside[s] ?? 0;
    }

    final updatedSections = [
      for (var s = 0; s < baseSections.length; s++)
        GalleryTimelineSection(
          start: baseSections[s].start + sectionExtraBefore[s]!,
          end:
              baseSections[s].end +
              sectionExtraBefore[s]! +
              (sectionExtraInside[s] ?? 0),
          date: baseSections[s].date,
          headerTop: baseSections[s].headerTop + sectionDeltaBefore[s]!,
          bottom:
              baseSections[s].bottom +
              sectionDeltaBefore[s]! +
              (sectionDeltaInside[s] ?? 0),
          paths: sectionPaths[s],
        ),
    ];

    final totalLength = slots.length + cumulativeExtra;
    final composed = _SegmentedTimelineLayout(
      chunks: chunks,
      totalLength: totalLength,
      sections: updatedSections,
      width: width,
      extent: baseLayout.extent + cumulativeDy,
      headerHeight: baseLayout.headerHeight,
    );

    return GalleryStackLayout._(
      entries: _VirtualEntries(slots, shifts, totalLength),
      layout: composed,
      covers: _VirtualCovers(slotStacks, shifts),
      frames: frames,
      panelFrames: panelFrames,
      lookupIndex: (path, _) {
        final key = galleryFilePathKey(path);
        final openIdx = openMemberIndex[key];
        if (openIdx != null) return openIdx;
        final slot = slotByPathKey[key];
        if (slot == null) return -1;
        return _slotToDisplay(slot, shifts);
      },
    );
  }

  GalleryStackLayout _resolveMasonrySections(
    List<({int slot, GalleryStack group})> active,
    Map<String, double>? drawerHeights,
  ) {
    final activeBySection = <int, List<({int slot, GalleryStack group})>>{};
    for (final item in active) {
      final secIdx = sectionByGroupId[item.group.id]!;
      (activeBySection[secIdx] ??= []).add(item);
    }

    final shifts = <_OpenShift>[];
    final frames = <String, StackFrame>{};
    final panelFrames = <StackFrame>[];
    final openMemberIndex = <String, int>{};
    final chunks = <_TileChunk>[];
    final updatedSections = <GalleryTimelineSection>[];

    var cumulativeExtra = 0;
    var cumulativeDy = 0.0;
    final baseSections = baseLayout.sections;
    final grouped = baseLayout.headerHeight > 0;

    int? cleanStartSlot;
    int? cleanStartDisplay;
    double? cleanMinTop;
    double cleanMaxBottom = 0;

    void flushClean(int endSlot) {
      if (cleanStartSlot == null) return;
      final count = endSlot - cleanStartSlot!;
      if (count > 0) {
        chunks.add(
          _BaseSliceChunk(
            displayStart: cleanStartDisplay!,
            displayEnd: cleanStartDisplay! + count,
            base: baseLayout,
            baseStart: cleanStartSlot!,
            baseEnd: endSlot,
            dy: cumulativeDy,
            minTop: cleanMinTop!,
            maxBottom: cleanMaxBottom,
          ),
        );
      }
      cleanStartSlot = null;
      cleanStartDisplay = null;
      cleanMinTop = null;
    }

    for (var s = 0; s < baseSections.length; s++) {
      final sec = baseSections[s];
      final dirtyItems = activeBySection[s];
      if (dirtyItems == null) {
        final displayStart = sec.start + cumulativeExtra;
        final secHeaderTop = sec.headerTop + cumulativeDy;
        final secBottom = sec.bottom + cumulativeDy;
        if (cleanStartSlot == null) {
          cleanStartSlot = sec.start;
          cleanStartDisplay = displayStart;
          cleanMinTop = secHeaderTop;
        }
        cleanMaxBottom = secBottom;
        updatedSections.add(
          GalleryTimelineSection(
            start: displayStart,
            end: displayStart + (sec.end - sec.start),
            date: sec.date,
            headerTop: secHeaderTop,
            bottom: secBottom,
            paths: sectionPaths[s],
          ),
        );
        continue;
      }

      flushClean(sec.start);

      final secLen = sec.end - sec.start;
      final secAspects = Float64List(secLen);
      secAspects.setRange(0, secLen, slotAspects, sec.start);

      final secSlotTiles = List<Rect>.filled(secLen, Rect.zero);
      final afterRow = <int, double Function(double)>{};
      final panels =
          <
            int,
            ({
              Rect bounds,
              Rect fullBounds,
              double anchorRelX,
              double contentLeft,
              bool compact,
              GalleryTimelineLayout layout,
            })
          >{};

      for (final item in dirtyItems) {
        final slot = item.slot;
        final g = item.group;
        final cached = panelMetrics(g);
        final fullHeight = cached.fullHeight;
        final animHeight = drawerHeights == null
            ? fullHeight
            : (drawerHeights[g.id] ?? fullHeight).clamp(0.0, fullHeight);
        final gapScale = fullHeight > 0
            ? (animHeight / fullHeight).clamp(0.0, 1.0)
            : 1.0;
        final topGap = drawerHeights == null
            ? stackPanelTopGap
            : stackPanelTopGap * gapScale;
        final bottomGap = drawerHeights == null
            ? stackPanelGap
            : stackPanelGap * gapScale;
        afterRow[slot] = (bottom) {
          final coverRect = secSlotTiles[slot - sec.start];
          final place = _horizontalPlacement(cached, coverRect);
          final fullBounds = Rect.fromLTWH(
            place.drawerLeft,
            bottom + stackPanelTopGap,
            cached.drawerWidth,
            fullHeight,
          );
          final bounds = Rect.fromLTWH(
            place.drawerLeft,
            bottom + topGap,
            cached.drawerWidth,
            animHeight,
          );
          panels[slot] = (
            bounds: bounds,
            fullBounds: fullBounds,
            anchorRelX: place.anchorRelX,
            contentLeft: bounds.left + cached.tilesInsetX,
            compact: cached.compact,
            layout: cached.layout,
          );
          return bounds.bottom + bottomGap;
        };
      }

      final headerTop = sec.headerTop + cumulativeDy;
      final contentTop = grouped
          ? headerTop + baseLayout.headerHeight
          : headerTop;
      final secResult = layoutGalleryTimelineSection(
        start: 0,
        end: secLen,
        top: contentTop,
        aspects: secAspects,
        tiles: secSlotTiles,
        tileIndexOffset: 0,
        viewMode: viewMode,
        contentWidth: contentWidth,
        tileSize: tileSize,
        gap: gap,
        leftPadding: galleryTimelineLeftPadding,
        afterRow: afterRow.isEmpty
            ? const {}
            : {for (final e in afterRow.entries) e.key - sec.start: e.value},
      );

      final secDisplayStart = sec.start + cumulativeExtra;
      final expandedRects = <Rect>[];
      var secExtra = 0;

      for (var i = sec.start; i < sec.end; i++) {
        final rect = secSlotTiles[i - sec.start];
        final g = slotStacks[i];
        final panel = panels[i];
        if (g == null || panel == null) {
          expandedRects.add(rect);
          continue;
        }
        final slot = slots[i];
        final coverDisplayIndex = secDisplayStart + expandedRects.length;
        expandedRects.add(rect);
        final first = secDisplayStart + expandedRects.length;
        final members = g.members;
        final memberEntries = [
          for (final e in members)
            GalleryTimelineEntry(
              path: e.path,
              modifiedAt: slot.modifiedAt,
              width: e.width,
              height: e.height,
              size: e.size,
            ),
        ];

        for (var k = 0; k < members.length; k++) {
          openMemberIndex[galleryFilePathKey(members[k].path)] = first + k;
          expandedRects.add(
            panel.layout.tiles[k].translate(
              panel.contentLeft,
              panel.bounds.top + stackDrawerContentOffset,
            ),
          );
        }
        final last = secDisplayStart + expandedRects.length - 1;
        final frame = StackFrame(
          g,
          panel.bounds,
          first,
          last,
          anchorRelX: panel.anchorRelX,
          compact: panel.compact,
          coverIndex: coverDisplayIndex,
          fullBounds: panel.fullBounds,
        );
        frames[g.id] = frame;
        panelFrames.add(frame);
        secExtra += members.length;
        shifts.add(
          _OpenShift(
            slot: i,
            extra: members.length,
            group: g,
            members: memberEntries,
          ),
        );
      }

      final secLayout = GalleryTimelineLayout.empty.withTiles(
        expandedRects,
        const [],
      );
      chunks.add(
        _OwnedChunk(
          displayStart: secDisplayStart,
          displayEnd: secDisplayStart + expandedRects.length,
          layout: secLayout,
          minTop: headerTop,
          maxBottom: secResult.bottom,
          panelClips: [
            for (final f in panelFrames)
              if (f.first >= secDisplayStart &&
                  f.last < secDisplayStart + expandedRects.length)
                (first: f.first, last: f.last, clipBottom: f.bounds.bottom),
          ],
        ),
      );

      updatedSections.add(
        GalleryTimelineSection(
          start: secDisplayStart,
          end: secDisplayStart + expandedRects.length,
          date: sec.date,
          headerTop: headerTop,
          bottom: secResult.bottom,
          paths: sectionPaths[s],
        ),
      );

      cumulativeExtra += secExtra;
      cumulativeDy += secResult.bottom - (sec.bottom + cumulativeDy);
    }

    flushClean(slots.length);

    final totalLength = slots.length + cumulativeExtra;
    final composed = _SegmentedTimelineLayout(
      chunks: chunks,
      totalLength: totalLength,
      sections: updatedSections,
      width: width,
      extent: baseLayout.extent + cumulativeDy,
      headerHeight: baseLayout.headerHeight,
    );

    return GalleryStackLayout._(
      entries: _VirtualEntries(slots, shifts, totalLength),
      layout: composed,
      covers: _VirtualCovers(slotStacks, shifts),
      frames: frames,
      panelFrames: panelFrames,
      lookupIndex: (path, _) {
        final key = galleryFilePathKey(path);
        final openIdx = openMemberIndex[key];
        if (openIdx != null) return openIdx;
        final slot = slotByPathKey[key];
        if (slot == null) return -1;
        return _slotToDisplay(slot, shifts);
      },
    );
  }
}

/// Preserve the raw, filtered timeline for the viewer and bulk operations.
/// Only the rendered indices change. Even a stack with thousands of images
/// participates in the same visible-window search as its neighbours.
class GalleryStackLayout {
  GalleryStackLayout(this.entries, this.layout)
    : covers = const {},
      frames = const {},
      _panelFrames = const [],
      _lookupIndex = _defaultIndexLookup;

  GalleryStackLayout._({
    required this.entries,
    required this.layout,
    required this.covers,
    required this.frames,
    required List<StackFrame> panelFrames,
    required int Function(String path, GalleryTimeline source) lookupIndex,
  }) : _panelFrames = panelFrames,
       _lookupIndex = lookupIndex;

  static int _defaultIndexLookup(String path, GalleryTimeline source) =>
      source.indexOfPath(path);

  final List<GalleryTimelineEntry> entries;
  final GalleryTimelineLayout layout;
  final Map<int, GalleryStack> covers;
  final Map<String, StackFrame> frames;
  final List<StackFrame> _panelFrames;
  final int Function(String path, GalleryTimeline source) _lookupIndex;

  int indexOf(String path, GalleryTimeline source) =>
      _lookupIndex(path, source);

  Iterable<String> pathsAt(int i) => covers[i]?.paths ?? [entries[i].path];

  /// 若显示索引 [index] 属于某个下侧展开抽屉内的成员，返回其 [StackFrame]。
  StackFrame? panelFrameAt(int index) {
    for (final f in _panelFrames) {
      if (index >= f.first && index <= f.last) return f;
    }
    return null;
  }

  static GalleryStackLayout build({
    required LocalGalleryState state,
    required double width,
    required GalleryStackBook book,
    required Map<String, GalleryStack> groups,
    required Set<String> open,
    GalleryStackBase? base,
    Map<String, double>? drawerHeights,
  }) {
    final resolvedBase =
        base ??
        GalleryStackBase.build(
          state: state,
          width: width,
          book: book,
          groups: groups,
        );
    return resolvedBase.resolve(open, drawerHeights: drawerHeights);
  }
}

class _OpenShift {
  const _OpenShift({
    required this.slot,
    required this.extra,
    required this.group,
    required this.members,
  });
  final int slot;
  final int extra;
  final GalleryStack group;
  final List<GalleryTimelineEntry> members;
}

int _slotToDisplay(int slot, List<_OpenShift> shifts) {
  var offset = 0;
  for (final s in shifts) {
    if (s.slot < slot) {
      offset += s.extra;
    } else {
      break;
    }
  }
  return slot + offset;
}

class _VirtualEntries extends ListBase<GalleryTimelineEntry> {
  _VirtualEntries(this._slots, this._shifts, this._length);
  final List<GalleryTimelineEntry> _slots;
  final List<_OpenShift> _shifts;
  final int _length;

  @override
  int get length => _length;

  @override
  set length(int _) => throw UnsupportedError('Read-only virtual list');

  @override
  GalleryTimelineEntry operator [](int index) {
    var delta = 0;
    for (final s in _shifts) {
      final start = s.slot + delta;
      if (index <= start) return _slots[index - delta];
      final first = start + 1;
      final end = first + s.members.length;
      if (index < end) return s.members[index - first];
      delta += s.extra;
    }
    return _slots[index - delta];
  }

  @override
  void operator []=(int _, GalleryTimelineEntry __) =>
      throw UnsupportedError('Read-only virtual list');
}

class _VirtualCovers extends MapBase<int, GalleryStack> {
  _VirtualCovers(this._slotStacks, this._shifts);
  final Map<int, GalleryStack> _slotStacks;
  final List<_OpenShift> _shifts;

  @override
  GalleryStack? operator [](Object? key) {
    if (key is! int) return null;
    var delta = 0;
    for (final s in _shifts) {
      final start = s.slot + delta;
      if (key <= start) return _slotStacks[key - delta];
      if (key <= start + s.members.length) return null;
      delta += s.extra;
    }
    return _slotStacks[key - delta];
  }

  @override
  Iterable<int> get keys sync* {
    for (final slot in _slotStacks.keys) {
      yield _slotToDisplay(slot, _shifts);
    }
  }

  @override
  void operator []=(int _, GalleryStack __) =>
      throw UnsupportedError('Read-only virtual map');

  @override
  void clear() => throw UnsupportedError('Read-only virtual map');

  @override
  GalleryStack? remove(Object? _) =>
      throw UnsupportedError('Read-only virtual map');
}

/// 保留折叠态原布局结构，只替换带完整成员路径的分组列表。
class _CollapsedSectionLayout extends GalleryTimelineLayout {
  _CollapsedSectionLayout(this._inner, List<GalleryTimelineSection> sections)
    : super.protected(
        tiles: _inner.tiles,
        sections: sections,
        width: _inner.width,
        extent: _inner.extent,
        headerHeight: _inner.headerHeight,
      );

  final GalleryTimelineLayout _inner;

  @override
  List<int> indicesIn(double top, double bottom) =>
      _inner.indicesIn(top, bottom);

  @override
  void collectIndicesInRange(
    double top,
    double bottom,
    int minIndex,
    int maxIndex,
    int displayOffset,
    List<int> out,
  ) => _inner.collectIndicesInRange(
    top,
    bottom,
    minIndex,
    maxIndex,
    displayOffset,
    out,
  );
}

sealed class _TileChunk {
  const _TileChunk({
    required this.displayStart,
    required this.displayEnd,
    required this.minTop,
    required this.maxBottom,
  });
  final int displayStart;
  final int displayEnd;
  final double minTop;
  final double maxBottom;

  Rect tileAt(int localIndex);
  void collectIndices(double top, double bottom, List<int> out);
}

class _BaseSliceChunk extends _TileChunk {
  const _BaseSliceChunk({
    required super.displayStart,
    required super.displayEnd,
    required this.base,
    required this.baseStart,
    required this.baseEnd,
    required this.dy,
    required super.minTop,
    required super.maxBottom,
  });

  final GalleryTimelineLayout base;
  final int baseStart;
  final int baseEnd;
  final double dy;

  @override
  Rect tileAt(int localIndex) {
    final rect = base.tiles[baseStart + localIndex];
    return dy == 0 ? rect : rect.translate(0, dy);
  }

  @override
  void collectIndices(double top, double bottom, List<int> out) {
    if (maxBottom <= top || minTop >= bottom) return;
    base.collectIndicesInRange(
      top - dy,
      bottom - dy,
      baseStart,
      baseEnd,
      displayStart,
      out,
    );
  }
}

class _PanelChunk extends _TileChunk {
  const _PanelChunk({
    required super.displayStart,
    required super.displayEnd,
    required this.subLayout,
    required this.contentLeft,
    required this.contentTop,
    required this.clipBottom,
  }) : super(minTop: contentTop, maxBottom: clipBottom);

  final GalleryTimelineLayout subLayout;
  final double contentLeft;
  final double contentTop;
  final double clipBottom;

  @override
  Rect tileAt(int localIndex) =>
      subLayout.tiles[localIndex].translate(contentLeft, contentTop);

  @override
  void collectIndices(double top, double bottom, List<int> out) {
    final effectiveBottom = math.min(bottom, clipBottom);
    if (effectiveBottom <= contentTop || top >= clipBottom) return;
    subLayout.collectIndicesInRange(
      top - contentTop,
      effectiveBottom - contentTop,
      0,
      subLayout.tiles.length,
      displayStart,
      out,
    );
  }
}

class _OwnedChunk extends _TileChunk {
  const _OwnedChunk({
    required super.displayStart,
    required super.displayEnd,
    required this.layout,
    required super.minTop,
    required super.maxBottom,
    required this.panelClips,
  });

  final GalleryTimelineLayout layout;
  final List<({int first, int last, double clipBottom})> panelClips;

  @override
  Rect tileAt(int localIndex) => layout.tiles[localIndex];

  @override
  void collectIndices(double top, double bottom, List<int> out) {
    if (maxBottom <= top || minTop >= bottom) return;
    final before = out.length;
    layout.collectIndicesInRange(
      top,
      bottom,
      0,
      layout.tiles.length,
      displayStart,
      out,
    );
    if (panelClips.isEmpty || out.length == before) return;
    var write = before;
    for (var i = before; i < out.length; i++) {
      final idx = out[i];
      var visible = true;
      for (final clip in panelClips) {
        if (idx >= clip.first && idx <= clip.last) {
          if (top >= clip.clipBottom ||
              layout.tiles[idx - displayStart].top >= clip.clipBottom) {
            visible = false;
          }
          break;
        }
      }
      if (visible) out[write++] = idx;
    }
    out.length = write;
  }
}

class _ChunkedRectList extends ListBase<Rect> {
  _ChunkedRectList(this._chunks, this._length);
  final List<_TileChunk> _chunks;
  final int _length;

  @override
  int get length => _length;

  @override
  set length(int _) => throw UnsupportedError('Read-only virtual list');

  @override
  Rect operator [](int index) {
    var lo = 0;
    var hi = _chunks.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final c = _chunks[mid];
      if (index < c.displayStart) {
        hi = mid - 1;
      } else if (index >= c.displayEnd) {
        lo = mid + 1;
      } else {
        return c.tileAt(index - c.displayStart);
      }
    }
    throw RangeError.index(index, this);
  }

  @override
  void operator []=(int _, Rect __) =>
      throw UnsupportedError('Read-only virtual list');
}

class _SegmentedTimelineLayout extends GalleryTimelineLayout {
  _SegmentedTimelineLayout({
    required List<_TileChunk> chunks,
    required int totalLength,
    required super.sections,
    required super.width,
    required super.extent,
    required super.headerHeight,
  }) : _chunks = chunks,
       super.protected(tiles: _ChunkedRectList(chunks, totalLength));

  final List<_TileChunk> _chunks;

  @override
  List<int> indicesIn(double top, double bottom) {
    if (isEmpty || bottom <= top) return const [];
    final out = <int>[];
    for (final chunk in _chunks) {
      chunk.collectIndices(top, bottom, out);
    }
    if (out.length > 1) {
      out.sort((a, b) {
        final cmp = tiles[a].top.compareTo(tiles[b].top);
        return cmp != 0 ? cmp : a.compareTo(b);
      });
    }
    return out;
  }
}
