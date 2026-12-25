import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:intl/intl.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';

import '../../../../data/services/gallery/gallery_group_mode.dart';
import '../../../../data/services/gallery/unified_gallery_service.dart'
    show GalleryTimelineEntry;
import '../../../ui/kit/ui_colors.dart';
import '../../../ui/kit/ui_glyph.dart';
import '../../../ui/kit/ui_text.dart';
import 'gallery_timeline_layout.dart';
import 'gallery_timeline_scale.dart';

/// 两个图库共用的局部时间尺。不分组或非时间排序时保留位置滑块。
class GalleryTimelineScrubber extends StatefulWidget {
  const GalleryTimelineScrubber({
    super.key,
    required this.layout,
    required this.entries,
    required this.groupMode,
    required this.scrollController,
    this.entriesIdentity,
    this.pendingOffset,
    this.thumbnail,
  });

  final GalleryTimelineLayout layout;
  final List<GalleryTimelineEntry> entries;
  final GalleryGroupMode groupMode;
  final ScrollController scrollController;

  /// 当仅高度动画推进而不改变条目序列时，传入稳定的标识避免每帧重置刻度缓存。
  final Object? entriesIdentity;

  /// 同帧滚动锚定尚未落盘时提供实时目标偏移。
  final double? Function()? pendingOffset;
  final FutureOr<ImageProvider?> Function(int index)? thumbnail;

  @override
  State<GalleryTimelineScrubber> createState() =>
      _GalleryTimelineScrubberState();
}

class _GalleryTimelineScrubberState extends State<GalleryTimelineScrubber>
    with TickerProviderStateMixin {
  static const _inset = 14.0;
  static const _edge = .11;

  late final AnimationController _zoom;
  late final Ticker _pan;
  Duration _lastFrame = Duration.zero;
  double _start = 0, _goal = 0, _anchor = 0, _pivot = 0;
  double? _hover;
  int? _pointer;
  bool _inside = false;

  // 同一行的多张图和最后一屏可能共用滚动位置。保留点中的准确索引。
  int? _picked;
  double? _pickedOffset;
  Widget? _ticks;
  Object? _ticksKey;

  int get _last => widget.entries.length - 1;
  double get _span => math.max(1.0, _last / math.pow(2, _zoom.value));
  bool get _dated =>
      _last > 0 &&
      widget.groupMode != GalleryGroupMode.none &&
      widget.layout.sections.firstOrNull?.hasHeader == true;
  double get _maxScroll {
    final sc = widget.scrollController;
    return sc.hasClients && sc.position.hasContentDimensions
        ? sc.position.maxScrollExtent
        : 0;
  }

  @override
  void initState() {
    super.initState();
    _zoom = AnimationController.unbounded(vsync: this)..addListener(_zoomFrame);
    _pan = createTicker(_panFrame);
  }

  @override
  void didUpdateWidget(GalleryTimelineScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.layout != oldWidget.layout) _picked = null;
    final entriesChanged =
        widget.entriesIdentity != null && oldWidget.entriesIdentity != null
        ? widget.entriesIdentity != oldWidget.entriesIdentity ||
              widget.entries.length != oldWidget.entries.length
        : widget.entries != oldWidget.entries;
    if (entriesChanged ||
        widget.groupMode != oldWidget.groupMode ||
        widget.scrollController != oldWidget.scrollController) {
      _stopDrag();
      _hover = null;
      _picked = null;
      _start = _anchor = _goal = _pivot = 0;
      _zoom.value = 0;
      _ticksKey = null;
    }
  }

  @override
  void dispose() {
    _zoom.dispose();
    _pan.dispose();
    super.dispose();
  }

  void _wheel(PointerScrollEvent event, double height) {
    if (!_dated || _last < 2 || _pointer != null || event.scrollDelta.dy == 0) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final p = ((event.localPosition.dy - _inset) / height).clamp(0.0, 1.0);
      final minSpan = math.min(_last / 2, math.max(1.0, height / 38));
      final maxZoom = math.max(1.0, math.log(_last / minSpan) / math.ln2);
      final delta = (event.scrollDelta.dy / 100).clamp(-2.0, 2.0);
      _goal = (_goal - delta).clamp(0.0, maxZoom);
      _hover = _pivot = p;
      _anchor = _start + _span * p;
      if (MediaQuery.disableAnimationsOf(context)) {
        _zoom.value = _goal;
      } else {
        _zoom.animateTo(
          _goal,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _zoomFrame() {
    if (!_dated) return;
    setState(() {
      _start = (_anchor - _pivot * _span).clamp(0.0, _last - _span);
    });
  }

  void _stopDrag() {
    _pointer = null;
    _pan.stop();
    if (!_inside) _hover = null;
  }

  void _drag(double fraction) {
    setState(() => _hover = fraction);
    _jump(fraction);
    if (_zoom.value > 0 && (fraction < _edge || fraction > 1 - _edge)) {
      if (!_pan.isActive) {
        _lastFrame = Duration.zero;
        _pan.start();
      }
    } else {
      _pan.stop();
    }
  }

  void _panFrame(Duration elapsed) {
    final dt = (elapsed - _lastFrame).inMicroseconds.clamp(0, 50000) / 1e6;
    _lastFrame = elapsed;
    if (dt == 0) return;
    final p = _hover!;
    final velocity = p < _edge ? p / _edge - 1 : 1 - (1 - p) / _edge;
    final next = (_start + velocity * velocity.abs() * .72 * _span * dt).clamp(
      0.0,
      _last - _span,
    );
    if (next == _start || _maxScroll <= 0) {
      _pan.stop();
      return;
    }
    setState(() => _start = next);
    _jump(p);
  }

  int _indexAt(double fraction) => (_start + fraction * _span).round().clamp(
    _start.ceil(),
    (_start + _span).floor(),
  );

  void _jump(double fraction) {
    final maxScroll = _maxScroll;
    if (maxScroll <= 0) return;
    final scroll = widget.scrollController;
    if (!_dated) {
      scroll.jumpTo(fraction * maxScroll);
      return;
    }
    final index = _indexAt(fraction);
    final top = widget.layout.tiles[index].top - widget.layout.headerHeight;
    final offset = index == _last ? maxScroll : top.clamp(0.0, maxScroll);
    _picked = index;
    _pickedOffset = offset;
    if (scroll.offset != offset) scroll.jumpTo(offset);
  }

  int _current(double offset, double maxScroll) {
    if (_picked != null && _pickedOffset == offset) return _picked!;
    if (offset <= 0) return 0;
    if (offset >= maxScroll) return _last;
    // 各排版都按行或最短列依序放图，顶边单调不减。
    final y = offset + widget.layout.headerHeight;
    final tiles = widget.layout.tiles;
    var lo = 0, hi = _last;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (tiles[mid].top < y) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  Widget _dateScale(GalleryTimelineScale scale, int current, String locale) {
    final key = (
      scale.start,
      scale.span,
      scale.height,
      scale.detailed ? current : null,
      locale,
      Theme.of(context),
    );
    if (_ticksKey == key) return _ticks!;
    _ticksKey = key;
    final c = context.ui;
    final marks = scale.marks(locale, current);
    return _ticks = Positioned.fill(
      child: RepaintBoundary(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final mark in marks)
              Positioned(
                top: _inset + scale.yAt(mark.index) - 8,
                left: 0,
                right: 6,
                height: 16,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (mark.label != null) ...[
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            mark.label!,
                            maxLines: 1,
                            style: UiText.sans(
                              11,
                              weight: mark.major
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: scale.detailed && mark.index == current
                                  ? c.accent
                                  : mark.major
                                  ? c.ink
                                  : c.muted,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    SizedBox.square(
                      dimension: 5,
                      child: Center(
                        child: Container(
                          width: mark.label == null ? 3 : 5,
                          height: mark.label == null ? 3 : 5,
                          decoration: BoxDecoration(
                            color: c.strong,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final locale = Localizations.localeOf(context).toLanguageTag();
    return LayoutBuilder(
      builder: (context, box) {
        final height = box.maxHeight - _inset * 2;
        if (height <= 0) return const SizedBox.shrink();
        double fraction(Offset pos) =>
            ((pos.dy - _inset) / height).clamp(0.0, 1.0);
        return AnimatedBuilder(
          animation: widget.scrollController,
          builder: (context, _) {
            final maxScroll = _maxScroll;
            if (maxScroll <= 0) return const SizedBox.shrink();
            final offset =
                (widget.pendingOffset?.call() ?? widget.scrollController.offset)
                    .clamp(0.0, maxScroll);
            final scale = _dated
                ? GalleryTimelineScale(widget.entries, _start, _span, height)
                : null;
            final current = scale == null ? 0 : _current(offset, maxScroll);
            final dragging = _pointer != null;
            final hover = _hover;
            final hovered = hover == null || scale == null
                ? null
                : _indexAt(hover);
            final detailed = scale?.detailed ?? false;
            final y = dragging
                ? hover! * height
                : scale?.yAt(current) ?? offset / maxScroll * height;
            final outside = scale != null && (y < -.01 || y > height + .01);
            final thumbY = _inset + y.clamp(0.0, height);
            final tipY =
                _inset +
                (hovered != null && detailed && !dragging
                    ? scale!.yAt(hovered)
                    : (hover ?? 0) * height);
            final tipHeight = detailed ? 40.0 : 28.0;

            return MouseRegion(
              cursor: SystemMouseCursors.resizeUpDown,
              onEnter: (event) {
                _inside = true;
                if (!dragging) {
                  setState(() => _hover = fraction(event.localPosition));
                }
              },
              onHover: (event) =>
                  setState(() => _hover = fraction(event.localPosition)),
              onExit: (_) {
                _inside = false;
                if (_pointer == null) setState(() => _hover = null);
              },
              child: Listener(
                key: const Key('gallery-timeline-scrubber'),
                behavior: HitTestBehavior.opaque,
                onPointerSignal: (e) {
                  if (e is PointerScrollEvent) _wheel(e, height);
                },
                onPointerDown: (e) {
                  if (_pointer != null || e.buttons != kPrimaryButton) return;
                  _zoom.stop();
                  _goal = _zoom.value;
                  if (outside &&
                      e.localPosition.dx >= box.maxWidth - 18 &&
                      (e.localPosition.dy - thumbY).abs() < 10) {
                    setState(
                      () => _start = (current - _span / 2).clamp(
                        0.0,
                        _last - _span,
                      ),
                    );
                    return;
                  }
                  _pointer = e.pointer;
                  _drag(fraction(e.localPosition));
                },
                onPointerMove: (e) {
                  if (e.pointer == _pointer) {
                    _drag(fraction(e.localPosition));
                  }
                },
                onPointerUp: (e) {
                  if (e.pointer == _pointer) setState(_stopDrag);
                },
                onPointerCancel: (e) {
                  if (e.pointer == _pointer) setState(_stopDrag);
                },
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      right: 8,
                      top: _inset,
                      bottom: _inset,
                      width: 1,
                      child: ColoredBox(color: c.border),
                    ),
                    if (scale != null) _dateScale(scale, current, locale),
                    if (outside)
                      Positioned(
                        right: 1,
                        top: thumbY - 7,
                        child: UiGlyph(
                          y < 0 ? UiGlyphs.chevronUp : UiGlyphs.chevronDown,
                          size: 15,
                          color: c.accent,
                          strokeWidth: 2.4,
                        ),
                      )
                    else
                      Positioned(
                        right: 2,
                        top: thumbY - 2,
                        width: 13,
                        height: 4,
                        child: DecoratedBox(
                          key: const Key('gallery-timeline-scrubber-thumb'),
                          decoration: BoxDecoration(
                            color: c.accent,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    if (hovered != null) ...[
                      if (!dragging && hovered != current)
                        Positioned(
                          right: 3,
                          top: tipY - 1,
                          width: 11,
                          height: 2,
                          child: ColoredBox(color: c.accent),
                        ),
                      if (detailed)
                        _highlight(
                          hovered,
                          offset,
                          box.maxWidth,
                          box.maxHeight,
                        ),
                      Positioned(
                        right: box.maxWidth + 5,
                        top: (tipY - tipHeight / 2).clamp(
                          0.0,
                          math.max(0.0, box.maxHeight - tipHeight),
                        ),
                        child: IgnorePointer(
                          child: Container(
                            height: tipHeight,
                            padding: const EdgeInsets.symmetric(horizontal: 9),
                            decoration: BoxDecoration(
                              color: c.control,
                              border: Border.all(color: c.border),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (detailed && widget.thumbnail != null)
                                  _TimeThumbnail(
                                    key: ObjectKey(widget.entries[hovered]),
                                    load: () => widget.thumbnail!(hovered),
                                  ),
                                Text(
                                  DateFormat.yMMMd(locale)
                                      .addPattern('H:mm')
                                      .format(
                                        widget.entries[hovered].modifiedAt,
                                      ),
                                  style: UiText.sans(12, color: c.ink),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _highlight(int index, double offset, double width, double height) {
    final rect = widget.layout.tiles[index].shift(Offset(0, -offset));
    if (rect.top < widget.layout.headerHeight || rect.bottom > height) {
      return const SizedBox.shrink();
    }
    return Positioned.fromRect(
      rect: rect.shift(Offset(width - widget.layout.width, 0)),
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: context.ui.accent, width: 2),
            borderRadius: BorderRadius.circular(6),
          ),
        ),
      ),
    );
  }
}

/// 只为停留的图片请求一张缩略图，快速划过时不排入解码队列。
class _TimeThumbnail extends StatefulWidget {
  const _TimeThumbnail({super.key, required this.load});
  final FutureOr<ImageProvider?> Function() load;

  @override
  State<_TimeThumbnail> createState() => _TimeThumbnailState();
}

class _TimeThumbnailState extends State<_TimeThumbnail> {
  late final Timer _delay;
  Future<ImageProvider?>? _image;

  @override
  void initState() {
    super.initState();
    _delay = Timer(const Duration(milliseconds: 100), () {
      final image = Future<ImageProvider?>.sync(widget.load);
      setState(() {
        _image = image;
      });
    });
  }

  @override
  void dispose() {
    _delay.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SizedBox.square(
          dimension: 30,
          child: ColoredBox(
            color: context.ui.border,
            child: FutureBuilder<ImageProvider?>(
              future: _image,
              builder: (context, snapshot) {
                final image = snapshot.data;
                if (image == null) return const SizedBox.shrink();
                return Image(
                  image: image,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
