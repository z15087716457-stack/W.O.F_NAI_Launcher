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

const stackHeaderHeight = 39.0;
const stackPanelGap = 8.0;

double galleryStackEntryAspect(GalleryTimelineEntry e) =>
    (e.aspectRatio ?? 1).clamp(.35, 3.0);

/// 图少且在当前视口宽度下放得下时行内展开，否则展开为下侧全宽抽屉。
bool isGalleryStackInline(
  GalleryStack group, {
  required double contentWidth,
  required double tileSize,
}) {
  final n = group.members.length;
  if (n > 6 || contentWidth <= 0 || contentWidth / n < 97) return false;
  final ratio = group.members.fold<double>(
    0,
    (v, item) => v + galleryStackEntryAspect(item),
  );
  return ratio * tileSize <= contentWidth * 1.35;
}

class StackFrame {
  StackFrame(
    this.group,
    this.bounds,
    this.first,
    this.last, {
    this.coverIndex = -1,
    Rect? fullBounds,
    this.inline = false,
    this.footer = false,
  }) : fullBounds = fullBounds ?? bounds;

  final GalleryStack group;
  final Rect bounds;
  final Rect fullBounds;
  final int first, last;
  final int coverIndex;
  final bool inline, footer;
}

typedef StackPanelMetrics = ({
  GalleryTimelineLayout layout,
  bool footer,
  double fullHeight,
});

/// 折叠态基准排版缓存：与 `open` 无关，仅在数据集、视图模式、宽度或分组变化时重建。
///
/// 展开、收起或切换抽屉时复用折叠态槽位、路径索引与干净分组的矩形，
/// 将 5 万张图场景的单次展开从全库重排（~440ms）降至局部/虚拟投影（<1ms）。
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

  /// 判断某图组在当前宽度/字号下是否为下侧大抽屉（非行内展开）。
  bool isPanel(GalleryStack group) => !isGalleryStackInline(
    group,
    contentWidth: contentWidth,
    tileSize: tileSize,
  );

  /// 所在分组的折叠槽位数（用于评估砌墙无分组超大单段动画成本）。
  int sectionSlotCountFor(String groupId) {
    final secIdx = sectionByGroupId[groupId];
    if (secIdx == null) return 0;
    final sec = baseLayout.sections[secIdx];
    return sec.end - sec.start;
  }

  StackPanelMetrics panelMetrics(GalleryStack group) =>
      _panelCache.putIfAbsent(group.id, () {
        final sub = computeGalleryTimelineLayout(
          entries: group.members,
          viewMode: viewMode,
          groupMode: GalleryGroupMode.none,
          width: width,
          tileSize: tileSize,
          gap: gap,
          leftPadding: galleryTimelineLeftPadding,
          rightPadding: galleryTimelineRightPadding,
          topPadding: 0,
          bottomPadding: 0,
        );
        final footer = sub.extent > tileSize * 1.65;
        final fullHeight = stackHeaderHeight + sub.extent + (footer ? 36 : 6);
        return (layout: sub, footer: footer, fullHeight: fullHeight);
      });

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
        inline: const {},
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
      inline: const {},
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

    final active = <({int slot, GalleryStack group, bool inline})>[];
    var hasInline = false;
    for (final id in open) {
      final slot = slotByGroupId[id];
      if (slot == null) continue;
      final group = slotStacks[slot]!;
      final inline = isGalleryStackInline(
        group,
        contentWidth: contentWidth,
        tileSize: tileSize,
      );
      if (inline) hasInline = true;
      active.add((slot: slot, group: group, inline: inline));
    }
    if (active.isEmpty) return collapsed;
    active.sort((a, b) => a.slot.compareTo(b.slot));

    // 快速通道 1：justified / grid 仅含下侧抽屉 -> O(1) 虚拟切片，零全库重排与拷贝
    if (!hasInline &&
        (viewMode == GalleryViewMode.justified ||
            viewMode == GalleryViewMode.grid)) {
      return _resolveVirtualPanels(active, drawerHeights);
    }

    // 快速通道 2：行内展开或瀑布流 -> 仅重排受影响的日期分组，其余分组 O(1) 复用并平移
    return _resolveIncrementalSections(active, drawerHeights);
  }

  GalleryStackLayout _resolveVirtualPanels(
    List<({int slot, GalleryStack group, bool inline})> panels,
    Map<String, double>? drawerHeights,
  ) {
    final shifts = <_OpenShift>[];
    final frames = <String, StackFrame>{};
    final panelFrames = <StackFrame>[];
    final openMemberIndex = <String, int>{};

    // 按原始行对抽屉分组（通常只有 1 个抽屉；单测可能同时打开多个）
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
      final rowPanels = <({int slot, GalleryStack group, bool inline})>[];
      while (pIndex < panels.length && panels[pIndex].slot <= rowEnd) {
        rowPanels.add(panels[pIndex]);
        pIndex++;
      }

      // 当前行内，抽屉按槽位依次紧跟在对应封面之后插入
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
        final gapY = drawerHeights == null
            ? stackPanelGap
            : stackPanelGap * gapScale;

        final fullBounds = Rect.fromLTWH(
          galleryTimelineLeftPadding,
          panelCursorBottom + stackPanelGap,
          contentWidth,
          fullHeight,
        );
        final bounds = Rect.fromLTWH(
          galleryTimelineLeftPadding,
          panelCursorBottom + gapY,
          contentWidth,
          animHeight,
        );
        panelCursorBottom = bounds.bottom;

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
          coverIndex: coverDisplayIndex,
          fullBounds: fullBounds,
          inline: false,
          footer: cached.footer,
        );
        frames[g.id] = frame;
        panelFrames.add(frame);
        shifts.add(
          _OpenShift(
            slot: s,
            extra: memberEntries.length,
            group: g,
            inline: false,
            members: memberEntries,
          ),
        );
        chunks.add(
          _PanelChunk(
            displayStart: first,
            displayEnd: last + 1,
            subLayout: cached.layout,
            contentTop: bounds.top + stackHeaderHeight,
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

    // 最后一个抽屉行之后的全部基础槽位
    addBaseChunk(cursorSlot, slots.length, cumulativeDy);

    // 汇总每个分组的索引偏移和纵坐标偏移（仅 O(分组数)，复用 sectionPaths）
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
      inline: const {},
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

  GalleryStackLayout _resolveIncrementalSections(
    List<({int slot, GalleryStack group, bool inline})> active,
    Map<String, double>? drawerHeights,
  ) {
    final activeBySection =
        <int, List<({int slot, GalleryStack group, bool inline})>>{};
    for (final item in active) {
      final secIdx = sectionByGroupId[item.group.id]!;
      (activeBySection[secIdx] ??= []).add(item);
    }

    final columns = math.max(
      1,
      ((contentWidth + gap) / (tileSize + gap)).floor(),
    );
    final cell = (contentWidth + gap) / columns - gap;

    final shifts = <_OpenShift>[];
    final frames = <String, StackFrame>{};
    final inlineMap = <int, StackFrame>{};
    final panelFrames = <StackFrame>[];
    final openMemberIndex = <String, int>{};
    final chunks = <_TileChunk>[];
    final updatedSections = <GalleryTimelineSection>[];

    var cumulativeExtra = 0;
    var cumulativeDy = 0.0;
    final baseSections = baseLayout.sections;
    final grouped = baseLayout.headerHeight > 0;

    // 合并相邻的干净分组为单个 _BaseSliceChunk，保证 chunk 总数极小（通常 3~5 个）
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

      final spans = <int, int>{};
      final afterRow = <int, double Function(double)>{};
      final panels =
          <
            int,
            ({
              Rect bounds,
              Rect fullBounds,
              GalleryTimelineLayout layout,
              bool footer,
            })
          >{};
      final inlineSlots = <int>{};

      for (final item in dirtyItems) {
        final slot = item.slot;
        final g = item.group;
        if (item.inline) {
          inlineSlots.add(slot);
          final n = g.members.length;
          final ratio = g.members.fold<double>(
            0,
            (v, e) => v + galleryStackEntryAspect(e),
          );
          secAspects[slot - sec.start] = math.max(ratio, n * 80 / tileSize);
          spans[slot] = math
              .max((n * 99 / cell).ceil(), ratio.round())
              .clamp(1, math.min(columns, n));
        } else {
          final cached = panelMetrics(g);
          final fullHeight = cached.fullHeight;
          final animHeight = drawerHeights == null
              ? fullHeight
              : (drawerHeights[g.id] ?? fullHeight).clamp(0.0, fullHeight);
          final gapScale = fullHeight > 0
              ? (animHeight / fullHeight).clamp(0.0, 1.0)
              : 1.0;
          final gapY = drawerHeights == null
              ? stackPanelGap
              : stackPanelGap * gapScale;
          afterRow[slot] = (bottom) {
            final fullBounds = Rect.fromLTWH(
              galleryTimelineLeftPadding,
              bottom + stackPanelGap,
              contentWidth,
              fullHeight,
            );
            final bounds = Rect.fromLTWH(
              galleryTimelineLeftPadding,
              bottom + gapY,
              contentWidth,
              animHeight,
            );
            panels[slot] = (
              bounds: bounds,
              fullBounds: fullBounds,
              layout: cached.layout,
              footer: cached.footer,
            );
            return bounds.bottom;
          };
        }
      }

      final headerTop = sec.headerTop + cumulativeDy;
      final contentTop = grouped
          ? headerTop + baseLayout.headerHeight
          : headerTop;
      final secSlotTiles = List<Rect>.filled(secLen, Rect.zero);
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
        spans: spans.isEmpty
            ? const {}
            : {for (final e in spans.entries) e.key - sec.start: e.value},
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
        final isInline = inlineSlots.contains(i);
        if (g == null || (!isInline && panel == null)) {
          expandedRects.add(rect);
          continue;
        }
        final slot = slots[i];
        final coverDisplayIndex = secDisplayStart + expandedRects.length;
        if (!isInline) {
          expandedRects.add(rect);
        }
        final first = secDisplayStart + expandedRects.length;
        final members = panel == null
            ? [g.cover, ...g.members.where((e) => e != g.cover)]
            : g.members;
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

        var x = rect.left;
        final sum = isInline
            ? members.fold<double>(0, (v, e) => v + galleryStackEntryAspect(e))
            : 0.0;
        for (var k = 0; k < members.length; k++) {
          final e = members[k];
          openMemberIndex[galleryFilePathKey(e.path)] = first + k;
          if (panel != null) {
            expandedRects.add(
              panel.layout.tiles[k].translate(
                0,
                panel.bounds.top + stackHeaderHeight,
              ),
            );
          } else {
            final available = rect.width - 2 * (members.length - 1);
            final w =
                available *
                (viewMode == GalleryViewMode.grid
                    ? 1 / members.length
                    : galleryStackEntryAspect(e) / sum);
            expandedRects.add(Rect.fromLTWH(x, rect.top, w, rect.height));
            x += w + 2;
          }
        }
        final last = secDisplayStart + expandedRects.length - 1;
        final frame = StackFrame(
          g,
          panel?.bounds ?? rect,
          first,
          last,
          coverIndex: isInline ? first : coverDisplayIndex,
          fullBounds: panel?.fullBounds ?? rect,
          inline: panel == null,
          footer: panel?.footer ?? false,
        );
        frames[g.id] = frame;
        if (frame.inline) {
          for (var idx = first; idx <= last; idx++) {
            inlineMap[idx] = frame;
          }
        } else {
          panelFrames.add(frame);
        }
        final extra = isInline ? members.length - 1 : members.length;
        secExtra += extra;
        shifts.add(
          _OpenShift(
            slot: i,
            extra: extra,
            group: g,
            inline: isInline,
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
      inline: inlineMap,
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
      inline = const {},
      _panelFrames = const [],
      _lookupIndex = _defaultIndexLookup;

  GalleryStackLayout._({
    required this.entries,
    required this.layout,
    required this.covers,
    required this.frames,
    required this.inline,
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
  final Map<int, StackFrame> inline;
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
    required this.inline,
    required this.members,
  });
  final int slot;
  final int extra;
  final GalleryStack group;
  final bool inline;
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
      if (s.inline) {
        if (index < start) return _slots[index - delta];
        final end = start + s.members.length;
        if (index < end) return s.members[index - start];
        delta += s.extra;
      } else {
        if (index <= start) return _slots[index - delta];
        final first = start + 1;
        final end = first + s.members.length;
        if (index < end) return s.members[index - first];
        delta += s.extra;
      }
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
      if (s.inline) {
        if (key < start) return _slotStacks[key - delta];
        if (key < start + s.members.length) return null;
        delta += s.extra;
      } else {
        if (key <= start) return _slotStacks[key - delta];
        if (key <= start + s.members.length) return null;
        delta += s.extra;
      }
    }
    return _slotStacks[key - delta];
  }

  @override
  Iterable<int> get keys sync* {
    final inlineSlots = {
      for (final s in _shifts)
        if (s.inline) s.slot,
    };
    for (final slot in _slotStacks.keys) {
      if (!inlineSlots.contains(slot)) {
        yield _slotToDisplay(slot, _shifts);
      }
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
    required this.contentTop,
    required this.clipBottom,
  }) : super(minTop: contentTop, maxBottom: clipBottom);

  final GalleryTimelineLayout subLayout;
  final double contentTop;
  final double clipBottom;

  @override
  Rect tileAt(int localIndex) =>
      subLayout.tiles[localIndex].translate(0, contentTop);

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
