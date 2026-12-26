import 'package:nai_launcher/core/utils/primary_activator.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/cache/thumbnail_cache_service.dart';
import '../../../../core/utils/localization_extension.dart';
import '../../../../data/models/gallery/local_image_record.dart';
import '../../../../data/services/gallery/gallery_filter_service.dart';
import '../../../../data/services/gallery/gallery_group_mode.dart';
import '../../../../data/services/gallery/gallery_sort.dart';
import '../../../../data/services/gallery/gallery_view_mode.dart';
import '../../../../data/services/gallery/unified_gallery_service.dart'
    show GalleryTimelineEntry;
import '../../../../data/services/thumbnail_service.dart';
import '../../../providers/canvas_settings_provider.dart';
import '../../../providers/local_gallery_focus_provider.dart';
import '../../../providers/local_gallery_provider.dart';
import '../../../providers/selection_mode_provider.dart';
import '../draggable_image_card.dart';
import '../gallery_state_views.dart';
import '../local_image_card.dart';
import '../../../providers/gallery_stacks_provider.dart';
import '../gallery_stack_controls.dart';
import 'gallery_stack_layout.dart';
import 'gallery_stack_widgets.dart';
import 'gallery_timeline_layout.dart';
import 'gallery_timeline_header.dart';
import 'gallery_timeline_scrubber.dart';

/// 卡片间距与内容边距（右侧留出时间轴宽度）
export 'gallery_timeline_layout.dart'
    show
        galleryTimelineGap,
        galleryTimelineLeftPadding,
        galleryTimelineRightPadding,
        galleryTimelineHeaderHeight;

/// 外部（快捷键、日期跳转）控制时间线滚动。
class GalleryTimelineController {
  _GalleryTimelineViewState? _state;

  bool get isAttached => _state != null;

  /// 按视口高度翻页（正数向下）
  void scrollByViewport(double factor) => _state?._scrollByViewport(factor);

  /// 跳到不晚于 [date] 的第一组（时间排序下）
  void jumpToDate(DateTime date) => _state?._jumpToDate(date);

  /// 让指定条目完整可见
  void reveal(int index) => _state?._revealSource(index);

  void collapseFocusedStack() => _state?._collapseFocusedStack();
}

/// 连续画廊：整库一次排版、只构建可见附近的卡片，按天/月分组，
/// 右侧时间轴快速定位。
class GalleryTimelineView extends ConsumerStatefulWidget {
  const GalleryTimelineView({
    super.key,
    this.controller,
    required this.onOpenViewer,
    required this.onContextMenu,
    required this.onUseImage,
    required this.onFavoriteMenu,
    required this.onClearFilters,
    this.onDeleteRequested,
    this.onImportFolder,
  });

  final GalleryTimelineController? controller;

  /// 打开大图（双击、空格、回车）
  final void Function(int index) onOpenViewer;
  final void Function(LocalImageRecord record, Offset position) onContextMenu;
  final Future<void> Function(LocalImageRecord record) onUseImage;
  final void Function(LocalImageRecord record, Offset anchor) onFavoriteMenu;
  final VoidCallback onClearFilters;
  final VoidCallback? onImportFolder;

  /// Delete 键：删除多选内容或当前查看的图片（由宿主确认）
  final VoidCallback? onDeleteRequested;

  @override
  ConsumerState<GalleryTimelineView> createState() =>
      _GalleryTimelineViewState();
}

typedef _BrowseKey = (GalleryBrowseScope, bool, String?, String?);
typedef _BrowseQuery = (FilterCriteria, GallerySortField, GallerySortDirection);
typedef _BrowsePosition = ({
  String? path,
  double tileOffset,
  double offset,
  _BrowseQuery query,
});

class _AnchoredScrollController extends ScrollController {
  double? _pendingPixels;

  double? get pendingPixels => _pendingPixels;

  void scheduleAnchor(double target) {
    _pendingPixels = target;
    if (hasClients) {
      final pos = position;
      if (pos is _AnchoredScrollPosition) {
        pos.pendingPixels = target;
      }
    }
  }

  void clearPendingAnchor() {
    _pendingPixels = null;
    if (hasClients) {
      final pos = position;
      if (pos is _AnchoredScrollPosition) {
        pos.pendingPixels = null;
      }
    }
  }

  double effectiveOffset(double maxExtent) {
    final raw = _pendingPixels ?? (hasClients ? offset : 0.0);
    return raw.clamp(0.0, math.max(0.0, maxExtent));
  }

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _AnchoredScrollPosition(
    physics: physics,
    context: context,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
    oldPosition: oldPosition,
    debugLabel: debugLabel,
    onApplied: () => _pendingPixels = null,
  );
}

class _AnchoredScrollPosition extends ScrollPositionWithSingleContext {
  _AnchoredScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
    required this.onApplied,
  });

  final VoidCallback onApplied;
  double? pendingPixels;
  bool _isDisposed = false;

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final target = pendingPixels;
    var corrected = false;
    if (target != null) {
      pendingPixels = null;
      onApplied();
      final clamped = target.clamp(minScrollExtent, maxScrollExtent);
      if (!hasPixels || (pixels - clamped).abs() > 0.01) {
        correctPixels(clamped);
        corrected = true;
      }
    }
    final result = super.applyContentDimensions(
      minScrollExtent,
      maxScrollExtent,
    );
    if (corrected) {
      scheduleMicrotask(() {
        if (!_isDisposed && hasPixels) notifyListeners();
      });
    }
    return result;
  }
}

class _GalleryTimelineViewState extends ConsumerState<GalleryTimelineView>
    with SingleTickerProviderStateMixin {
  final _AnchoredScrollController _scroll = _AnchoredScrollController();
  final FocusNode _focusNode = FocusNode(debugLabel: 'gallery-timeline');
  late final AnimationController _drawerAnim;

  GalleryTimelineLayout _layout = GalleryTimelineLayout.empty;
  _LayoutKey? _layoutKey;
  _BaseCacheKey? _baseCacheKey;
  GalleryStackBase? _stackBase;
  int? _datasetId;
  GalleryStackLayout _display = GalleryStackLayout(
    const [],
    GalleryTimelineLayout.empty,
  );
  (GalleryStackBook, Set<String>, bool)? _stackKey;
  Set<String> _effectiveOpen = const {};

  /// 单一活跃下侧抽屉的展开/收起高度过渡动画状态。
  String? _animPanelId;
  bool _animClosing = false;
  double _animVisualHeight = 0;

  /// 展开底行图组时，用于随抽屉生长同步把至少第一行内容带入视口的目标高度跨度。
  double _animRevealSpan = 0;
  bool _anchorFallbackScheduled = false;

  _BrowseKey? _browseKey;
  _BrowseQuery? _browseQuery;
  final _browsePositions = <_BrowseKey, _BrowsePosition>{};
  double _viewportHeight = 0;

  /// 已构建区域（内容坐标），滚动离开时才重建可见卡片
  final _window = GalleryTimelineWindow();
  double get _builtTop => _window.top;
  double get _builtBottom => _window.bottom;
  String? _lastPreloadKey;
  final _prewarmedStacks = <Object, DateTime>{};
  bool _reducedMotion = false;

  @override
  void initState() {
    super.initState();
    _drawerAnim =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 240),
          )
          ..addListener(_onDrawerAnimTick)
          ..addStatusListener(_onDrawerAnimStatus);
    widget.controller?._state = this;
    _scroll.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(GalleryTimelineView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._state = null;
      widget.controller?._state = this;
    }
  }

  @override
  void dispose() {
    _drawerAnim.dispose();
    widget.controller?._state = null;
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Map<String, double>? _currentDrawerHeights() {
    final id = _animPanelId;
    if (id == null) return null;
    if (!_animClosing && _drawerAnim.isCompleted) return null;
    final v = _drawerAnim.value.clamp(0.0, 1.0);
    final t = _animClosing
        ? math.pow(v, 1.35).toDouble()
        : Curves.easeOutCubic.transform(v);
    return {id: _animVisualHeight * t};
  }

  void _resolveCurrentDisplay() {
    final base = _stackBase;
    if (base == null) return;
    final renderOpen = _animClosing && _animPanelId != null
        ? {..._effectiveOpen, _animPanelId!}
        : _effectiveOpen;
    _display = base.resolve(renderOpen, drawerHeights: _currentDrawerHeights());
    _layout = _display.layout;
  }

  void _syncOpeningRevealScroll() {
    final id = _animPanelId;
    if (id == null ||
        _animClosing ||
        _animRevealSpan <= 0 ||
        !_scroll.hasClients ||
        _viewportHeight <= 0) {
      return;
    }
    final frame = _display.frames[id];
    if (frame == null ||
        frame.coverIndex < 0 ||
        frame.coverIndex >= _layout.tiles.length) {
      return;
    }
    final coverTop = _layout.tiles[frame.coverIndex].top;
    final maxScroll = math.max(0.0, _layout.extent - _viewportHeight);
    final curOffset = _scroll.effectiveOffset(maxScroll);
    final revealBottom =
        frame.bounds.top + math.min(frame.bounds.height, _animRevealSpan);
    if (revealBottom <= curOffset + _viewportHeight) return;
    final minCoverScreenY = _layout.headerHeight + 8.0;
    final desired = math.min(
      coverTop - minCoverScreenY,
      revealBottom - _viewportHeight,
    );
    if (desired > curOffset + 0.5) {
      _scroll.scheduleAnchor(desired);
      _scheduleAnchorFallback();
    }
  }

  void _onDrawerAnimTick() {
    if (!mounted || _stackBase == null || _animPanelId == null) return;
    setState(() {
      _resolveCurrentDisplay();
      _syncOpeningRevealScroll();
    });
  }

  void _onDrawerAnimStatus(AnimationStatus status) {
    if (!mounted || _animPanelId == null) return;
    if (status == AnimationStatus.completed && !_animClosing) {
      final revealSpan = _animRevealSpan;
      final completedId = _animPanelId!;
      _animPanelId = null;
      _animRevealSpan = 0;
      _lastPreloadKey = null;
      setState(() {
        _resolveCurrentDisplay();
        if (revealSpan > 0 && _scroll.hasClients && _viewportHeight > 0) {
          final frame = _display.frames[completedId];
          if (frame != null &&
              frame.coverIndex >= 0 &&
              frame.coverIndex < _layout.tiles.length) {
            final coverTop = _layout.tiles[frame.coverIndex].top;
            final maxScroll = math.max(0.0, _layout.extent - _viewportHeight);
            final curOffset = _scroll.effectiveOffset(maxScroll);
            final revealBottom =
                frame.bounds.top + math.min(frame.bounds.height, revealSpan);
            if (revealBottom > curOffset + _viewportHeight) {
              final desired = math.min(
                coverTop - (_layout.headerHeight + 8.0),
                revealBottom - _viewportHeight,
              );
              if (desired > curOffset + 0.5) {
                _scroll.scheduleAnchor(desired);
                _scheduleAnchorFallback();
              }
            }
          }
        }
      });
    } else if (status == AnimationStatus.dismissed && _animClosing) {
      _animPanelId = null;
      _animClosing = false;
      _animRevealSpan = 0;
      _lastPreloadKey = null;
      setState(_resolveCurrentDisplay);
    }
  }

  void _stopDrawerAnim() {
    _drawerAnim.stop();
    _animPanelId = null;
    _animClosing = false;
    _animVisualHeight = 0;
    _animRevealSpan = 0;
  }

  /// 所有图组统一纯向下单开，仅取最近打开的一个有效图组。
  Set<String> _enforceSingleOpenSet(Set<String> open, GalleryStackBase base) {
    if (open.length <= 1 || !base.hasStacks) return open;
    String? latest;
    for (final id in open) {
      if (base.slotByGroupId.containsKey(id)) latest = id;
    }
    return latest == null ? const {} : {latest};
  }

  String? _panelIdIn(Set<String> open, GalleryStackBase base) {
    if (!base.hasStacks) return null;
    for (final id in open) {
      if (base.slotByGroupId.containsKey(id)) return id;
    }
    return null;
  }

  bool _canAnimatePanel(GalleryStackBase base, String panelId) {
    if (_reducedMotion) return false;
    if (base.viewMode == GalleryViewMode.masonry &&
        base.sectionSlotCountFor(panelId) > 2000) {
      return false;
    }
    return true;
  }

  void _scheduleAnchorFallback() {
    if (_anchorFallbackScheduled) return;
    _anchorFallbackScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _anchorFallbackScheduled = false;
      if (!mounted || !_scroll.hasClients) return;
      final pending = _scroll.pendingPixels;
      if (pending != null) {
        _scroll.clearPendingAnchor();
        final target = pending.clamp(0.0, _scroll.position.maxScrollExtent);
        if ((_scroll.offset - target).abs() > 0.5) {
          _scroll.jumpTo(target);
        }
      }
    });
  }

  List<GalleryTimelineEntry> get _entries => _display.entries;

  int _index(String path) =>
      _display.indexOf(path, ref.read(localGalleryNotifierProvider).timeline);
  void _openViewer(int index) {
    final path = _entries[index].path;
    final raw = ref
        .read(localGalleryNotifierProvider)
        .timeline
        .indexOfPath(path);
    if (raw >= 0) widget.onOpenViewer(raw);
  }

  // ============================================================
  // 滚动与可见窗口
  // ============================================================

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final offset = _scroll.offset;
    final viewport = _viewportHeight;
    if (_window.needsUpdate(offset, viewport)) {
      setState(() => _resetWindow(offset));
    }
  }

  void _resetWindow(double offset) {
    _window.reset(offset, _viewportHeight);
  }

  void _scrollByViewport(double factor) {
    if (!_scroll.hasClients) return;
    final target = (_scroll.offset + _viewportHeight * 0.9 * factor).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    _scroll.jumpTo(target);
  }

  void _jumpToDate(DateTime date) {
    if (!_scroll.hasClients) return;
    final state = ref.read(localGalleryNotifierProvider);
    final target = DateTime(date.year, date.month, date.day);
    final descending = state.sortDirection == GallerySortDirection.descending;
    for (final section in _layout.sections) {
      final entry = _entries[section.start].modifiedAt;
      final day = DateTime(entry.year, entry.month, entry.day);
      final reached = descending ? !day.isAfter(target) : !day.isBefore(target);
      if (reached) {
        final top = section.hasHeader
            ? section.headerTop
            : _layout.tiles[section.start].top;
        _scroll.jumpTo(top.clamp(0.0, _scroll.position.maxScrollExtent));
        return;
      }
    }
    _scroll.jumpTo(_scroll.position.maxScrollExtent);
  }

  void _revealSource(int index) {
    final timeline = ref.read(localGalleryNotifierProvider).timeline;
    if (index >= 0 && index < timeline.length) {
      _reveal(_index(timeline.entries[index].path));
    }
  }

  void _reveal(int index) {
    if (!_scroll.hasClients) return;
    final target = _layout.offsetToReveal(
      index,
      _scroll.offset,
      _viewportHeight,
    );
    if (index < 0 || index >= _layout.tiles.length) return;
    var next = target;
    if (_display.frames.values.any(
      (f) => index >= f.first && index <= f.last,
    )) {
      final top =
          _layout.tiles[index].top -
          _layout.headerHeight -
          stackStickyBarHeight -
          6;
      if (top < _scroll.offset) next = top;
    }
    if (next != null) {
      _scroll.jumpTo(next.clamp(0.0, _scroll.position.maxScrollExtent));
    }
  }

  // ============================================================
  // 选择与查看
  // ============================================================

  void _handleTap(int index) {
    final entries = _entries;
    if (index < 0 || index >= entries.length) return;
    final path = entries[index].path;
    final selection = ref.read(localGallerySelectionNotifierProvider);
    final selectionNotifier = ref.read(
      localGallerySelectionNotifierProvider.notifier,
    );
    final focusNotifier = ref.read(localGalleryFocusNotifierProvider.notifier);
    final keyboard = HardwareKeyboard.instance;
    final isCtrl = keyboard.isPrimaryOrWindowsMetaPressed;
    final isShift = keyboard.isShiftPressed;
    _focusNode.requestFocus();

    if (isShift) {
      final anchorPath =
          selection.lastSelectedId ??
          ref.read(localGalleryFocusNotifierProvider);
      final anchor = anchorPath == null ? -1 : _index(anchorPath);
      if (anchor >= 0) {
        final from = math.min(anchor, index);
        final to = math.max(anchor, index);
        selectionNotifier.enter();
        selectionNotifier.selectAll([
          for (var i = from; i <= to; i++) ..._display.pathsAt(i),
        ]);
      } else {
        _toggleSelection(index);
      }
      focusNotifier.focus(path);
      return;
    }

    if (selection.isActive || isCtrl) {
      if (!selection.isActive) {
        selectionNotifier.enter();
      }
      _toggleSelection(index);
      return;
    }

    final cover = _display.covers[index];
    if (cover != null) ref.read(galleryStacksProvider).toggle(cover.id);
    focusNotifier.focus(path);
    unawaited(
      ref.read(localGalleryNotifierProvider.notifier).recordViewed(path),
    );
  }

  void _toggleSelection(int index) {
    final path = _entries[index].path;
    final notifier = ref.read(localGallerySelectionNotifierProvider.notifier);
    final group = _display.covers[index];
    if (group != null) {
      final chosen = ref
          .read(localGallerySelectionNotifierProvider)
          .selectedIds;
      if (group.paths.every(chosen.contains)) {
        notifier.deselectAll(group.paths);
      } else {
        notifier.enterAndSelect(path);
        notifier.selectAll(group.paths);
      }
    } else if (ref.read(localGallerySelectionNotifierProvider).isActive) {
      notifier.toggle(path);
    } else {
      notifier.enterAndSelect(path);
    }
    ref.read(localGalleryFocusNotifierProvider.notifier).focus(path);
  }

  void _toggleSection(GalleryTimelineSection section) {
    final entries = _entries;
    final paths =
        section.paths ??
        [for (var i = section.start; i < section.end; i++) entries[i].path];
    final selection = ref.read(localGallerySelectionNotifierProvider);
    final notifier = ref.read(localGallerySelectionNotifierProvider.notifier);
    final allSelected = paths.every(selection.selectedIds.contains);
    if (allSelected) {
      notifier.deselectAll(paths);
      if (ref.read(localGallerySelectionNotifierProvider).selectedIds.isEmpty) {
        notifier.exit();
      }
    } else {
      notifier.enter();
      notifier.selectAll(paths);
    }
  }

  bool _collapseFocusedStack() {
    final stacks = ref.read(galleryStacksProvider);
    final expanded = stacks.open.where(_display.frames.containsKey);
    if (expanded.isEmpty) return false;
    final focused = ref.read(localGalleryFocusNotifierProvider);
    final id = focused == null ? null : stacks.book.idFor(focused);
    stacks.toggle(id != null && expanded.contains(id) ? id : expanded.last);
    return true;
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (_animClosing &&
        (key == LogicalKeyboardKey.arrowLeft ||
            key == LogicalKeyboardKey.arrowRight ||
            key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown)) {
      // A closing drawer still paints its children, but they are no longer
      // valid keyboard targets. Navigate on the collapsed layout immediately.
      _stopDrawerAnim();
      _lastPreloadKey = null;
      setState(_resolveCurrentDisplay);
    }
    final entries = _entries;
    final focused = ref.read(localGalleryFocusNotifierProvider);
    final current = focused == null ? -1 : _index(focused);

    if (key == LogicalKeyboardKey.escape) {
      final selection = ref.read(localGallerySelectionNotifierProvider);
      if (selection.isActive) {
        ref.read(localGallerySelectionNotifierProvider.notifier).exit();
        return KeyEventResult.handled;
      }
      if (_collapseFocusedStack()) return KeyEventResult.handled;
      if (focused != null) {
        ref.read(localGalleryFocusNotifierProvider.notifier).clear();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (current < 0) return KeyEventResult.ignored;
      final raw = ref
          .read(localGalleryNotifierProvider)
          .timeline
          .indexOfPath(focused!);
      if (raw >= 0) widget.onOpenViewer(raw);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete) {
      if (widget.onDeleteRequested == null) return KeyEventResult.ignored;
      if (event is KeyDownEvent) widget.onDeleteRequested!();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      return KeyEventResult.handled;
    }

    int next;
    if (key == LogicalKeyboardKey.arrowRight) {
      next = current < 0 ? 0 : current + 1;
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      next = current < 0 ? 0 : current - 1;
    } else if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      next = current < 0
          ? 0
          : _verticalNeighbor(
              current,
              down: key == LogicalKeyboardKey.arrowDown,
            );
    } else {
      return KeyEventResult.ignored;
    }
    if (entries.isEmpty) return KeyEventResult.handled;
    // The drawer repeats its cover as a selectable member. Its header tile
    // cannot own a second path-based focus stop (Left would loop forever).
    final step = current >= 0 && next < current ? -1 : 1;
    while (next >= 0 && next < entries.length && _isDrawerCover(next)) {
      next += step;
    }
    if (next < 0 || next >= entries.length) return KeyEventResult.handled;
    ref
        .read(localGalleryFocusNotifierProvider.notifier)
        .focus(entries[next].path);
    if (!ref.read(localGallerySelectionNotifierProvider).isActive) {
      unawaited(
        ref
            .read(localGalleryNotifierProvider.notifier)
            .recordViewed(entries[next].path),
      );
    }
    _reveal(next);
    return KeyEventResult.handled;
  }

  bool _isDrawerCover(int index) {
    final group = _display.covers[index];
    return group != null &&
        _display.frames.containsKey(group.id) &&
        !(_animClosing && _animPanelId == group.id);
  }

  /// 上下方向键：在上一行/下一行找水平中心最近的条目
  int _verticalNeighbor(int index, {required bool down}) {
    final rect = _layout.tiles[index];
    final probeX = rect.center.dx;
    var probeY = down ? rect.bottom + galleryTimelineGap + 1 : rect.top - 2;
    for (var attempt = 0; attempt < 6; attempt++) {
      final candidates = _layout.indicesIn(probeY - 1, probeY + 1);
      if (candidates.isNotEmpty) {
        var best = candidates.first;
        var bestDistance = double.infinity;
        for (final candidate in candidates) {
          if (candidate == index || _isDrawerCover(candidate)) continue;
          final distance = (_layout.tiles[candidate].center.dx - probeX).abs();
          if (distance < bestDistance) {
            best = candidate;
            bestDistance = distance;
          }
        }
        if (bestDistance.isFinite) return best;
      }
      probeY += down ? 24 : -24;
    }
    return index;
  }

  // ============================================================
  // 构建
  // ============================================================

  GalleryTimelineLayout _layoutFor(
    LocalGalleryState state,
    double width,
    (GalleryStackBook, Set<String>, bool) stacks,
    Map<String, GalleryStack> groups,
  ) {
    final key = _LayoutKey(
      timeline: state.timeline,
      width: width,
      viewMode: state.viewMode,
      groupMode: state.effectiveGroupMode,
      tileSize: state.columnWidth,
    );
    final timeAnchored =
        state.isTimeSorted &&
        !state.timeline.semanticRanked &&
        state.browseScope != GalleryBrowseScope.recent;
    final baseKey = _BaseCacheKey(
      layout: key,
      book: stacks.$1,
      groups: groups,
      enabled: stacks.$3,
      timeAnchored: timeAnchored,
    );
    final baseChanged = baseKey != _baseCacheKey || _stackBase == null;
    if (!baseChanged && _stackKey == stacks) {
      return _layout;
    }

    final previous = _display;
    final priorKey = _stackKey;
    final sameDataset =
        _layoutKey?.timeline.datasetId == state.timeline.datasetId;
    final hadClients = _scroll.hasClients;
    final oldOffset = hadClients
        ? _scroll.effectiveOffset(
            math.max(0.0, previous.layout.extent - _viewportHeight),
          )
        : 0.0;

    if (baseChanged) {
      _stopDrawerAnim();
      _prewarmedStacks.clear();
      _baseCacheKey = baseKey;
      _stackBase = GalleryStackBase.build(
        state: state,
        width: width,
        book: stacks.$1,
        groups: stacks.$3 ? groups : const {},
      );
    }

    final base = _stackBase!;
    final enforcedOpen = _enforceSingleOpenSet(stacks.$2, base);

    final prevLogicalOpen = _effectiveOpen;
    _layoutKey = key;
    _stackKey = stacks;
    _effectiveOpen = enforcedOpen;
    _lastPreloadKey = null;

    final stackToggleOnly =
        !baseChanged && sameDataset && priorKey != null && priorKey != stacks;

    if (stackToggleOnly && hadClients && base.hasStacks) {
      final prevPanelId = _panelIdIn(prevLogicalOpen, base);
      final nextPanelId = _panelIdIn(enforcedOpen, base);
      final oldLayout = previous.layout;

      double clampCoverScreenY(double rawScreenY, double tileHeight) =>
          rawScreenY.clamp(
            base.baseLayout.headerHeight + 8,
            math.max(
              base.baseLayout.headerHeight + 8,
              _viewportHeight - tileHeight - 8,
            ),
          );

      if (nextPanelId != null && nextPanelId != prevPanelId) {
        // 打开新抽屉（或互斥切换：直接关闭旧抽屉 A，并平滑展开新抽屉 B）
        final resumingClosingSelf = _animClosing && _animPanelId == nextPanelId;
        final resumeProgress = resumingClosingSelf ? _drawerAnim.value : 0.0;
        _stopDrawerAnim();
        final slotB = base.slotByGroupId[nextPanelId]!;
        final groupB = base.slotStacks[slotB]!;
        final existingFrameB = previous.frames[nextPanelId];
        final oldBIdx = existingFrameB != null && existingFrameB.coverIndex >= 0
            ? existingFrameB.coverIndex
            : previous.indexOf(groupB.cover.path, state.timeline);
        final oldScreenY = oldBIdx >= 0 && oldBIdx < oldLayout.tiles.length
            ? oldLayout.tiles[oldBIdx].top - oldOffset
            : null;
        final metrics = base.panelMetrics(groupB);
        scheduleMicrotask(() {
          if (mounted) _prewarmStackDrawer(groupB);
        });
        final firstRowRevealSpan = math.min(
          metrics.fullHeight,
          stackDrawerContentOffset +
              metrics.firstRowHeight +
              stackDrawerPaddingBottom +
              10.0,
        );
        final animate =
            _canAnimatePanel(base, nextPanelId) && resumeProgress < 0.99;
        if (animate) {
          // Setting a value notifies listeners synchronously inside layout.
          // Prime the controller before binding it to a visible drawer.
          _drawerAnim.value = resumeProgress.clamp(0.0, 0.99);
          _animPanelId = nextPanelId;
          _animClosing = false;
          _animVisualHeight = math.min(
            metrics.fullHeight,
            math.max(_viewportHeight, 480.0),
          );
          _animRevealSpan = firstRowRevealSpan;
          _drawerAnim.duration = const Duration(milliseconds: 240);
          _drawerAnim.forward();
        }
        _resolveCurrentDisplay();

        final newFrameB = _display.frames[nextPanelId];
        final to = newFrameB != null && newFrameB.coverIndex >= 0
            ? newFrameB.coverIndex
            : _display.indexOf(groupB.cover.path, state.timeline);
        if (oldScreenY != null && to >= 0 && to < _layout.tiles.length) {
          final coverTop = _layout.tiles[to].top;
          final coverHeight = _layout.tiles[to].height;
          final minY = base.baseLayout.headerHeight + 8.0;
          double targetY;
          if (!animate && newFrameB != null && _viewportHeight > 0) {
            // 减弱动画/瞬间展开：直接把抽屉至少第一行滚入视口，但不把封面顶出顶部。
            final neededSpan =
                (newFrameB.fullBounds.top - coverTop) + firstRowRevealSpan;
            final maxY = math.max(minY, _viewportHeight - neededSpan);
            targetY = oldScreenY.clamp(minY, maxY);
          } else {
            targetY = clampCoverScreenY(oldScreenY, coverHeight);
          }
          final targetOffset = coverTop - targetY;
          if ((targetOffset - oldOffset).abs() > 0.5) {
            _scroll.scheduleAnchor(targetOffset);
            _scheduleAnchorFallback();
          }
        }
        return _layout;
      }

      if (prevPanelId != null && nextPanelId == null) {
        // 主动收起当前抽屉：封面在视口内时播 185ms 逆向像素上吸收回效
        final oldFrameA = previous.frames[prevPanelId];
        final oldCoverTop =
            oldFrameA != null &&
                oldFrameA.coverIndex >= 0 &&
                oldFrameA.coverIndex < oldLayout.tiles.length
            ? oldLayout.tiles[oldFrameA.coverIndex].top
            : null;
        final coverVisible =
            oldCoverTop != null &&
            oldCoverTop >= oldOffset + oldLayout.headerHeight - 80 &&
            oldCoverTop < oldOffset + _viewportHeight;
        if (oldFrameA != null &&
            coverVisible &&
            _canAnimatePanel(base, prevPanelId)) {
          _stopDrawerAnim();
          _drawerAnim.value = 1;
          _animPanelId = prevPanelId;
          _animClosing = true;
          _animVisualHeight = math.min(
            oldFrameA.bounds.height,
            math.max(_viewportHeight, 480.0),
          );
          _drawerAnim.duration = const Duration(milliseconds: 185);
          _drawerAnim.reverse();
          _resolveCurrentDisplay();
          return _layout;
        }
        _stopDrawerAnim();
        _resolveCurrentDisplay();
        if (oldFrameA != null && oldCoverTop != null) {
          final to = _display.indexOf(
            oldFrameA.group.cover.path,
            state.timeline,
          );
          if (to >= 0 && to < _layout.tiles.length) {
            final targetY = clampCoverScreenY(
              oldCoverTop - oldOffset,
              _layout.tiles[to].height,
            );
            final targetOffset = _layout.tiles[to].top - targetY;
            if ((targetOffset - oldOffset).abs() > 0.5) {
              _scroll.scheduleAnchor(targetOffset);
              _scheduleAnchorFallback();
            }
          }
        }
        return _layout;
      }
    }

    // 常规路径：切换平铺/归组、宽度/模式改变等
    if (_animPanelId != null &&
        !_animClosing &&
        !enforcedOpen.contains(_animPanelId)) {
      _stopDrawerAnim();
    }
    _resolveCurrentDisplay();

    if (sameDataset &&
        priorKey != null &&
        priorKey != stacks &&
        hadClients &&
        !_layout.isEmpty) {
      final old = previous.layout;
      final removed = previous.frames.values
          .where(
            (f) =>
                !_display.frames.containsKey(f.group.id) &&
                f.bounds.bottom > oldOffset &&
                f.bounds.top < oldOffset + _viewportHeight,
          )
          .firstOrNull;
      final added = _display.frames.values
          .where((f) => !previous.frames.containsKey(f.group.id))
          .firstOrNull;
      final path = removed?.group.cover.path ?? added?.group.cover.path;
      final from = removed != null && removed.coverIndex >= 0
          ? removed.coverIndex
          : path == null
          ? old
                .indicesIn(
                  oldOffset + old.headerHeight,
                  oldOffset + _viewportHeight,
                )
                .firstOrNull
          : previous.indexOf(path, state.timeline);
      if (from != null && from >= 0 && from < previous.entries.length) {
        final to = added != null && added.coverIndex >= 0
            ? added.coverIndex
            : _display.indexOf(previous.entries[from].path, state.timeline);
        if (to >= 0 && to < _layout.tiles.length) {
          var y = old.tiles[from].top - oldOffset;
          if (removed != null || added != null) {
            y = y.clamp(
              _layout.headerHeight + 8,
              math.max(
                _layout.headerHeight + 8,
                _viewportHeight - _layout.tiles[to].height - 8,
              ),
            );
          }
          final target = _layout.tiles[to].top - y;
          if ((target - oldOffset).abs() > 0.5) {
            _scroll.scheduleAnchor(target);
            _scheduleAnchorFallback();
          }
        }
      }
    }
    return _layout;
  }

  void _syncDataset(LocalGalleryState state) {
    final timeline = state.timeline;
    if (_datasetId == timeline.datasetId) {
      return;
    }
    final criteria = state.filterCriteria;
    final key = (
      state.browseScope,
      criteria.showFavoritesOnly,
      criteria.categoryId,
      criteria.collectionId,
    );
    final query = (criteria, state.sortField, state.sortDirection);
    if (_browseKey != null && _scroll.hasClients) {
      final offset = _scroll.offset;
      final index = _layout
          .indicesIn(offset + _layout.headerHeight, offset + _viewportHeight)
          .firstOrNull;
      _browsePositions[_browseKey!] = (
        path: index == null ? null : _entries[index].path,
        tileOffset: index == null ? 0 : offset - _layout.tiles[index].top,
        offset: offset,
        query: _browseQuery!,
      );
    }
    final saved = _browseKey != key ? _browsePositions[key] : null;
    final isFirst = _datasetId == null;
    _datasetId = timeline.datasetId;
    _browseKey = key;
    _browseQuery = query;
    if (isFirst) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _datasetId != timeline.datasetId) {
        return;
      }
      var offset = 0.0;
      if (saved != null && saved.query == query) {
        final index = saved.path == null
            ? -1
            : _display.indexOf(saved.path!, timeline);
        offset = index < 0
            ? saved.offset
            : _layout.tiles[index].top + saved.tileOffset;
      }
      _scroll.jumpTo(offset.clamp(0.0, _scroll.position.maxScrollExtent));
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(
      localGalleryNotifierProvider.select(
        (s) => (
          timeline: s.timeline,
          viewMode: s.viewMode,
          groupMode: s.effectiveGroupMode,
          tileSize: s.columnWidth,
          isInitialized: s.isInitialized,
          isLoading: s.isLoading,
          hasSessionFilters: s.hasSessionFilters,
          criteria: s.filterCriteria,
          totalCount: s.totalCount,
          browseScope: s.browseScope,
        ),
      ),
    );
    final galleryState = ref.read(localGalleryNotifierProvider);
    _reducedMotion =
        ref.watch(canvasReducedMotionNotifierProvider) ||
        MediaQuery.disableAnimationsOf(context);
    _syncDataset(galleryState);
    final stacks = ref.watch(
      galleryStacksProvider.select((s) => (s.book, s.open, s.enabled)),
    );
    final groups = ref.watch(galleryVisibleStacksProvider);
    // Opening from a badge or the inspector must acquire the same keyboard
    // scope as tapping the picture itself. Background refreshes never do.
    ref.listen(galleryStacksProvider.select((s) => s.open), (
      previous,
      current,
    ) {
      if (previous == null) return;
      if (current.difference(previous).any(groups.containsKey)) {
        _focusNode.requestFocus();
      }
      // Esc, the badge, the inspector and "collapse all" share this path.
      // Do this synchronously so the very next key targets the visible photo.
      final focused = ref.read(localGalleryFocusNotifierProvider);
      final owner = ref.read(galleryStacksProvider);
      if (focused == null || !owner.enabled) return;
      final id = owner.book.idFor(focused);
      if (id == null || !previous.contains(id) || current.contains(id)) return;
      final cover = ref.read(galleryVisibleStacksProvider)[id]?.cover.path;
      if (cover != null && cover != focused) {
        ref.read(localGalleryFocusNotifierProvider.notifier).focus(cover);
      }
    });

    if (!state.isInitialized || (state.isLoading && state.timeline.isEmpty)) {
      return const GalleryLoadingView();
    }
    if (state.timeline.isEmpty) {
      if (state.browseScope == GalleryBrowseScope.trash
          ? state.criteria.searchQuery.trim().isNotEmpty
          : state.hasSessionFilters) {
        return GalleryNoResultsView(onClearFilters: widget.onClearFilters);
      }
      if (state.browseScope == GalleryBrowseScope.stacks) {
        return Center(child: Text(context.l10n.galleryStackEmpty));
      }
      if (state.browseScope != GalleryBrowseScope.library) {
        return Center(
          child: Text(
            state.browseScope == GalleryBrowseScope.trash
                ? context.l10n.localGallery_trashEmpty
                : context.l10n.localGallery_recentViewsEmpty,
          ),
        );
      }
      final criteria = state.criteria;
      final favorites = criteria.showFavoritesOnly;
      final all =
          !favorites &&
          criteria.categoryId == null &&
          criteria.categoryFolderPath == null &&
          criteria.collectionId == null;
      return GalleryEmptyView(
        favorites: favorites,
        allImages: all,
        naiOnly: criteria.naiOnly,
        scopeCount: all || state.totalCount == 0
            ? state.totalCount
            : favorites && criteria.naiOnly
            ? ref.watch(galleryFavoriteCountProvider).valueOrNull
            : null,
        onShowNonNai: () => ref
            .read(localGalleryNotifierProvider.notifier)
            .changeNaiOnlyPreference(false),
        onImportFolder: widget.onImportFolder,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewport = constraints.maxHeight;
        final viewportChanged = _viewportHeight != viewport;
        _viewportHeight = viewport;
        final layout = _layoutFor(
          galleryState,
          constraints.maxWidth,
          stacks,
          groups,
        );
        final extent = math.max(layout.extent, viewport);
        final maxScroll = math.max(0.0, extent - viewport);
        final offset = _scroll.effectiveOffset(maxScroll);
        double? readPendingOffset() =>
            _scroll.pendingPixels?.clamp(0.0, maxScroll).toDouble();
        if (viewportChanged || _window.needsUpdate(offset, viewport)) {
          _resetWindow(offset);
        }
        final closingId = _animClosing ? _animPanelId : null;
        final entriesIdentity = (
          state.timeline.datasetId,
          stacks.$1,
          stacks.$3,
          _effectiveOpen,
          closingId,
        );
        return Focus(
          focusNode: _focusNode,
          onKeyEvent: _handleKey,
          child: GalleryStackDropRegion(
            display: _display,
            scroll: _scroll,
            enabled: state.browseScope != GalleryBrowseScope.trash && stacks.$3,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(scrollbars: false),
                    child: SingleChildScrollView(
                      key: const Key('gallery-timeline-scroll'),
                      controller: _scroll,
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () {
                          _focusNode.requestFocus();
                          ref
                              .read(localGalleryFocusNotifierProvider.notifier)
                              .clear();
                        },
                        child: SizedBox(
                          height: extent,
                          width: constraints.maxWidth,
                          child: _TimelineTiles(
                            entries: _entries,
                            display: _display,
                            layout: layout,
                            builtTop: _builtTop,
                            builtBottom: _builtBottom,
                            effectiveOffset: offset,
                            closingDrawerId: closingId,
                            closeProgress: _animClosing
                                ? (1.0 - _drawerAnim.value).clamp(0.0, 1.0)
                                : 0.0,
                            reducedMotion: _reducedMotion,
                            isAnimating: _drawerAnim.isAnimating,
                            viewportHeight: _viewportHeight,
                            onTap: _handleTap,
                            onDoubleTap: _openViewer,
                            onToggleSelection: _toggleSelection,
                            onToggleSection: _toggleSection,
                            onContextMenu: widget.onContextMenu,
                            onUseImage: widget.onUseImage,
                            onFavoriteMenu: widget.onFavoriteMenu,
                            onPrewarmStack: _prewarmStackDrawer,
                            onWindowBuilt: _afterWindowBuilt,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (layout.headerHeight > 0)
                  Positioned(
                    left: 0,
                    right: galleryTimelineRightPadding,
                    top: 0,
                    height: layout.headerHeight,
                    child: _StickyHeader(
                      layout: layout,
                      scrollController: _scroll,
                      pendingOffset: readPendingOffset,
                      onToggleSection: _toggleSection,
                    ),
                  ),
                if (_display.frames.isNotEmpty)
                  StackStickyHeaders(
                    display: _display,
                    scroll: _scroll,
                    pendingOffset: readPendingOffset,
                    closingDrawerId: closingId,
                  ),
                Positioned(
                  top: 0,
                  right: 0,
                  bottom: 0,
                  width: galleryTimelineRightPadding,
                  child: GalleryTimelineScrubber(
                    layout: layout,
                    entries: _entries,
                    entriesIdentity: entriesIdentity,
                    pendingOffset: readPendingOffset,
                    groupMode: state.groupMode,
                    scrollController: _scroll,
                    thumbnail: (index) async {
                      final path = _entries[index].path;
                      final cache = ThumbnailCacheService.instance;
                      await cache.init();
                      final thumb = await cache.getOrGenerateThumbnail(path);
                      return thumb == null ? null : FileImage(File(thumb));
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 轻量预热堆叠抽屉首屏成员（最多 12 张）：提前回填 SQLite 记录、校验已有磁盘缩略图路径
  /// 并解码写入 Flutter `ImageCache`，不触发新缩略图生成，避免首次展开时闪灰。
  void _prewarmStackDrawer(GalleryStack group) {
    final base = _stackBase;
    if (!mounted || base == null || group.members.isEmpty) return;
    final quality = ref.read(localGalleryNotifierProvider).thumbnailQuality;
    final dpr = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0;
    final dedupeKey = (
      group.id,
      quality,
      dpr,
      base.width,
      base.tileSize,
      group.members.length,
    );
    final now = DateTime.now();
    final last = _prewarmedStacks[dedupeKey];
    if (last != null && now.difference(last).inSeconds < 3) return;
    if (_prewarmedStacks.length >= 64) {
      _prewarmedStacks.remove(_prewarmedStacks.keys.first);
    }
    _prewarmedStacks[dedupeKey] = now;

    final metrics = base.panelMetrics(group);
    final tiles = metrics.layout.tiles;
    if (tiles.isEmpty) return;
    final firstTop = tiles.first.top;
    final maxHeight = _viewportHeight > 0 ? _viewportHeight : 720.0;
    final targets =
        <
          ({
            GalleryTimelineEntry entry,
            ThumbnailSize tier,
            ({int? width, int? height}) decode,
          })
        >[];
    final count = math.min(group.members.length, math.min(tiles.length, 12));
    for (var i = 0; i < count; i++) {
      final tile = tiles[i];
      if (tile.top - firstTop >= maxHeight) break;
      final m = group.members[i];
      final w = m.width ?? 0;
      final h = m.height ?? 0;
      final aspect = w > 0 && h > 0 ? w / h : tile.width / tile.height;
      final tier = resolveThumbnailTier(
        tile.width,
        dpr,
        quality,
        cardHeight: tile.height,
        imageAspect: aspect,
      );
      final decode = thumbnailCoverCacheDecodeSize(
        cardWidth: tile.width,
        cardHeight: tile.height,
        imageAspect: aspect,
        devicePixelRatio: dpr,
        quality: quality,
        tier: tier,
      );
      targets.add((entry: m, tier: tier, decode: decode));
    }
    if (targets.isEmpty) return;

    ref.read(localGalleryNotifierProvider.notifier).ensureRecords([
      for (final t in targets) t.entry.path,
    ]);

    final cache = ThumbnailCacheService.instance;
    for (final t in targets) {
      unawaited(
        () async {
          var thumbPath = cache.peekVerifiedThumbnailPath(
            t.entry.path,
            size: t.tier,
            originalModifiedAt: t.entry.modifiedAt,
          );
          thumbPath ??= await cache.getThumbnailPath(
            t.entry.path,
            size: t.tier,
          );
          if (thumbPath == null || !mounted) return;
          final provider = ResizeImage.resizeIfNeeded(
            t.decode.width,
            t.decode.height,
            FileImage(File(thumbPath)),
          );
          await precacheImage(provider, context, onError: (_, __) {});
        }().catchError((Object _) {}),
      );
    }
  }

  /// 可见窗口重建后：请求可见记录、预取下一屏缩略图。
  void _afterWindowBuilt(List<int> visibleIndices) {
    final entries = _entries;
    if (entries.isEmpty) return;
    ref.read(localGalleryNotifierProvider.notifier).ensureRecords([
      for (final index in visibleIndices)
        if (index < entries.length) entries[index].path,
    ]);
    // 抽屉高度过渡动画期间暂缓低优先级下一屏预取，动画落地后再补预热。
    if (_drawerAnim.isAnimating) return;

    final quality = ref.read(localGalleryNotifierProvider).thumbnailQuality;
    final dpr = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0;
    final ahead = _layout.indicesIn(
      _builtBottom,
      _builtBottom + _viewportHeight,
    );
    if (ahead.isEmpty) return;
    final preloadKey = '${ahead.first}-${ahead.last}-$quality';
    if (preloadKey == _lastPreloadKey) return;
    _lastPreloadKey = preloadKey;
    unawaited(
      () async {
        final service = ThumbnailService.instance;
        await service.initialize();
        for (final index in ahead) {
          if (index >= entries.length) continue;
          unawaited(
            service.preloadThumbnail(
              entries[index].path,
              size: resolveThumbnailTier(
                _layout.tiles[index].width,
                dpr,
                quality,
                cardHeight: _layout.tiles[index].height,
                imageAspect:
                    (entries[index].width ?? 0) > 0 &&
                        (entries[index].height ?? 0) > 0
                    ? entries[index].width! / entries[index].height!
                    : _layout.tiles[index].width / _layout.tiles[index].height,
              ),
              priority: ThumbnailPriority.low,
            ),
          );
        }
      }().catchError((Object _) {}),
    );
  }
}

class _LayoutKey {
  const _LayoutKey({
    required this.timeline,
    required this.width,
    required this.viewMode,
    required this.groupMode,
    required this.tileSize,
  });

  final GalleryTimeline timeline;
  final double width;
  final GalleryViewMode viewMode;
  final GalleryGroupMode groupMode;
  final double tileSize;

  @override
  bool operator ==(Object other) =>
      other is _LayoutKey &&
      identical(other.timeline, timeline) &&
      other.width == width &&
      other.viewMode == viewMode &&
      other.groupMode == groupMode &&
      other.tileSize == tileSize;

  @override
  int get hashCode => Object.hash(
    identityHashCode(timeline),
    width,
    viewMode,
    groupMode,
    tileSize,
  );
}

class _BaseCacheKey {
  const _BaseCacheKey({
    required this.layout,
    required this.book,
    required this.groups,
    required this.enabled,
    required this.timeAnchored,
  });

  final _LayoutKey layout;
  final GalleryStackBook book;
  final Map<String, GalleryStack> groups;
  final bool enabled;
  final bool timeAnchored;

  @override
  bool operator ==(Object other) =>
      other is _BaseCacheKey &&
      other.layout == layout &&
      identical(other.book, book) &&
      identical(other.groups, groups) &&
      other.enabled == enabled &&
      other.timeAnchored == timeAnchored;

  @override
  int get hashCode => Object.hash(
    layout,
    identityHashCode(book),
    identityHashCode(groups),
    enabled,
    timeAnchored,
  );
}

/// 已构建窗口内的卡片与分组标题。
class _TimelineTiles extends ConsumerStatefulWidget {
  const _TimelineTiles({
    required this.entries,
    required this.display,
    required this.layout,
    required this.builtTop,
    required this.builtBottom,
    required this.effectiveOffset,
    required this.closingDrawerId,
    required this.closeProgress,
    required this.reducedMotion,
    required this.isAnimating,
    required this.viewportHeight,
    required this.onTap,
    required this.onDoubleTap,
    required this.onToggleSelection,
    required this.onToggleSection,
    required this.onContextMenu,
    required this.onUseImage,
    required this.onFavoriteMenu,
    required this.onPrewarmStack,
    required this.onWindowBuilt,
  });

  final List<GalleryTimelineEntry> entries;
  final GalleryStackLayout display;
  final GalleryTimelineLayout layout;
  final double builtTop;
  final double builtBottom;
  final double effectiveOffset;
  final String? closingDrawerId;
  final double closeProgress;
  final bool reducedMotion;
  final bool isAnimating;
  final double viewportHeight;
  final void Function(int index) onTap;
  final void Function(int index) onDoubleTap;
  final void Function(int index) onToggleSelection;
  final void Function(GalleryTimelineSection section) onToggleSection;
  final void Function(LocalImageRecord record, Offset position) onContextMenu;
  final Future<void> Function(LocalImageRecord record) onUseImage;
  final void Function(LocalImageRecord record, Offset anchor) onFavoriteMenu;
  final void Function(GalleryStack group) onPrewarmStack;
  final void Function(List<int> visibleIndices) onWindowBuilt;

  @override
  ConsumerState<_TimelineTiles> createState() => _TimelineTilesState();
}

class _TimelineTilesState extends ConsumerState<_TimelineTiles> {
  Object? _notifiedWindow;

  void _notifyWindow(List<int> indices) {
    final window = (
      widget.layout,
      widget.builtTop,
      widget.builtBottom,
      widget.isAnimating,
    );
    if (window == _notifiedWindow) return;
    _notifiedWindow = window;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _notifiedWindow == window) widget.onWindowBuilt(indices);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(localGalleryNotifierProvider.select((s) => s.recordsRevision));
    final notifier = ref.read(localGalleryNotifierProvider.notifier);
    final selection = ref.watch(localGallerySelectionNotifierProvider);
    final focused = ref.watch(localGalleryFocusNotifierProvider);
    final trash = ref.watch(
      localGalleryNotifierProvider.select(
        (s) => s.browseScope == GalleryBrowseScope.trash,
      ),
    );
    final entries = widget.entries;
    final layout = widget.layout;
    final offset = widget.effectiveOffset;
    final visibleTop = offset - widget.viewportHeight * 0.25;
    final visibleBottom = offset + widget.viewportHeight * 1.25;
    final indices = layout.indicesIn(widget.builtTop, widget.builtBottom);
    _notifyWindow(indices);

    final selectedPaths = selection.isActive
        ? selection.selectedIds.toList()
        : null;
    final children = <Widget>[];
    for (final section in layout.sections) {
      if (!section.hasHeader) continue;
      if (section.headerTop + layout.headerHeight < widget.builtTop) continue;
      if (section.headerTop > widget.builtBottom) break;
      children.add(
        Positioned(
          key: ValueKey('header-${section.start}'),
          left: 0,
          right: galleryTimelineRightPadding,
          top: section.headerTop,
          height: layout.headerHeight,
          child: GalleryTimelineSectionHeader(
            section: section,
            onToggle: () => widget.onToggleSection(section),
          ),
        ),
      );
    }

    // 兜底保证 Stack 子节点 ValueKey 唯一，同时让封面卡片在展开/收起大抽屉时始终
    // 保留原 ValueKey(entry.path)，避免销毁重建导致闪灰；抽屉内成员副本使用独立键。
    final seenOuter = <String>{};
    final seenDrawer = <String>{};
    final drawerTiles = <String, List<Widget>>{};

    for (final index in indices) {
      if (index >= entries.length) continue;
      final entry = entries[index];
      final panelFrame = widget.display.panelFrameAt(index);
      final cover = widget.display.covers[index];
      final isPanelCover =
          cover != null &&
          widget.display.frames.containsKey(cover.id) &&
          cover.id != widget.closingDrawerId;
      final identity = panelFrame != null
          ? 'panel:${panelFrame.group.id}:${entry.path}'
          : entry.path;
      if (panelFrame != null) {
        if (!seenDrawer.add(identity)) continue;
      } else {
        if (!seenOuter.add(identity)) continue;
      }
      final rect = layout.tiles[index];
      // 抽屉成员与置顶旧封面均读取真实条目的 modifiedAt / size，避免 SQLite 回填后触发误判重载闪烁；
      // 虚拟条目自身仍保留 slotTime 以维护右侧时间轴二分单调性。
      final memberOffset = panelFrame != null ? index - panelFrame.first : -1;
      final recordEntry =
          panelFrame != null &&
              memberOffset >= 0 &&
              memberOffset < panelFrame.group.members.length
          ? panelFrame.group.members[memberOffset]
          : (cover?.cover ?? entry);
      final record = notifier.recordFor(recordEntry);
      final selected = selection.selectedIds;
      final isSelected = cover == null
          ? selected.contains(entry.path)
          : selected.isNotEmpty && cover.paths.every(selected.contains);
      final mixed =
          cover != null &&
          !isSelected &&
          selected.isNotEmpty &&
          cover.paths.any(selected.contains);
      final isVisible = rect.bottom > visibleTop && rect.top < visibleBottom;
      final tile = Positioned(
        key: ValueKey(identity),
        left: panelFrame != null
            ? rect.left - panelFrame.bounds.left
            : rect.left,
        top: panelFrame != null ? rect.top - panelFrame.bounds.top : rect.top,
        width: rect.width,
        height: rect.height,
        child: RepaintBoundary(
          child: StackCoverTile(
            group: cover,
            expanded: isPanelCover,
            onPrewarm: cover != null && !isPanelCover
                ? () => widget.onPrewarmStack(cover)
                : null,
            child: LocalImageCard(
              record: record,
              stackCover: cover != null,
              mixed: mixed,
              width: rect.width,
              height: rect.height,
              imageWidth: entry.width,
              imageHeight: entry.height,
              isSelected: isSelected,
              isFocused:
                  (focused == entry.path && !isPanelCover) ||
                  (cover != null &&
                      !isPanelCover &&
                      focused != null &&
                      cover.paths.contains(focused)),
              selectionMode: selection.isActive,
              isVisible: isVisible,
              priority: isVisible
                  ? ThumbnailPriority.highest
                  : ThumbnailPriority.normal,
              onTap: () => widget.onTap(index),
              onDoubleTap: () => widget.onDoubleTap(index),
              onLongPress: () => widget.onToggleSelection(index),
              onSelectionToggle: () => widget.onToggleSelection(index),
              onSecondaryTapDown: (details) =>
                  widget.onContextMenu(record, details.globalPosition),
              onFavoriteToggle: trash
                  ? null
                  : (anchor) => widget.onFavoriteMenu(record, anchor),
              onUseImage: trash ? null : () => widget.onUseImage(record),
              dragWrapper: trash
                  ? null
                  : DraggableImageCard.createDragWrapper(
                      record: record,
                      stackFeedback: true,
                      selectedPaths: selection.isActive && (isSelected || mixed)
                          ? selectedPaths
                          : cover?.paths,
                    ),
            ),
          ),
        ),
      );
      if (panelFrame != null) {
        (drawerTiles[panelFrame.group.id] ??= []).add(tile);
      } else {
        children.add(tile);
      }
    }

    for (final f in widget.display.frames.values) {
      if (f.bounds.bottom < widget.builtTop ||
          f.bounds.top > widget.builtBottom) {
        continue;
      }
      final isClosing = f.group.id == widget.closingDrawerId;
      final animating =
          isClosing || f.bounds.height < f.fullBounds.height - 0.5;
      children.add(
        Positioned(
          key: ValueKey('drawer:${f.group.id}'),
          left: f.bounds.left,
          top: f.bounds.top,
          width: f.bounds.width,
          height: f.bounds.height,
          child: StackDrawerShell(
            frame: f,
            closing: isClosing,
            closeProgress: isClosing ? widget.closeProgress : 0.0,
            reducedMotion: widget.reducedMotion,
            animatingHeight: animating,
            children: drawerTiles[f.group.id] ?? const [],
          ),
        ),
      );
    }
    return Stack(clipBehavior: Clip.none, children: children);
  }
}

/// 分组标题：日期 + 数量，悬停或有选中时出现整组选择圈。
class GalleryTimelineSectionHeader extends ConsumerWidget {
  const GalleryTimelineSectionHeader({
    super.key,
    required this.section,
    required this.onToggle,
    this.opaque = false,
  });
  final GalleryTimelineSection section;
  final VoidCallback onToggle;
  final bool opaque;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(
      localGalleryNotifierProvider.select((s) => s.effectiveGroupMode),
    );
    final selection = ref.watch(localGallerySelectionNotifierProvider);
    final entries = ref.watch(
      localGalleryNotifierProvider.select((s) => s.timeline.entries),
    );
    var selected = 0;
    if (selection.selectedIds.isNotEmpty) {
      if (section.paths != null) {
        selected = section.paths!.where(selection.selectedIds.contains).length;
      } else {
        for (
          var i = section.start;
          i < section.end && i < entries.length;
          i++
        ) {
          if (selection.selectedIds.contains(entries[i].path)) selected++;
        }
      }
    }
    return GalleryTimelineGroupHeader(
      section: section,
      groupMode: mode,
      selectedCount: selected,
      opaque: opaque,
      onToggle: onToggle,
      reducedMotion: ref.watch(canvasReducedMotionNotifierProvider),
    );
  }
}

/// 吸顶分组标题：当前分组固定在顶部，下一组标题接近时被推上去。
class _StickyHeader extends StatelessWidget {
  const _StickyHeader({
    required this.layout,
    required this.scrollController,
    this.pendingOffset,
    required this.onToggleSection,
  });

  final GalleryTimelineLayout layout;
  final ScrollController scrollController;
  final double? Function()? pendingOffset;
  final void Function(GalleryTimelineSection section) onToggleSection;

  @override
  Widget build(BuildContext context) => GalleryTimelineStickyHeader(
    layout: layout,
    scrollController: scrollController,
    pendingOffset: pendingOffset,
    headerBuilder: (section) => GalleryTimelineSectionHeader(
      key: ValueKey('sticky-${section.start}'),
      section: section,
      opaque: true,
      onToggle: () => onToggleSection(section),
    ),
  );
}
