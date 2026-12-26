import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/navigation/retained_branch_viewport.dart';
import 'ui_colors.dart';

/// 弹层贴在哪：[point] 是全局坐标；[alignBottom] 为 true 时弹层底边对齐这一点（向上长）。
/// [alignRight] 为 true 时弹层右边对齐这一点（向左长，工具栏右端的菜单）。
/// 弹层整体夹在窗口内、四周留 4。
@immutable
class UiPopoverAnchor {
  const UiPopoverAnchor(
    this.point, {
    this.alignBottom = false,
    this.alignRight = false,
  });
  final Offset point;
  final bool alignBottom;
  final bool alignRight;

  // 按值比较：弹层用 `ValueKey(anchor)` 决定是否重放淡入，宿主每次重建都会新建
  // 锚点；按引用比较时外层一刷新（如设置页 Agent 状态、Skill 列表），菜单就从透明重来，看着一直闪。
  @override
  bool operator ==(Object other) =>
      other is UiPopoverAnchor &&
      other.point == point &&
      other.alignBottom == alignBottom &&
      other.alignRight == alignRight;

  @override
  int get hashCode => Object.hash(point, alignBottom, alignRight);

  /// 贴在 [context] 对应组件的右侧：[dx] 是离右边缘的距离，[dy] 是相对顶边（或底边）的偏移。
  static UiPopoverAnchor beside(
    BuildContext context, {
    double dx = 12,
    double dy = 0,
    bool alignBottom = false,
  }) {
    final box = context.findRenderObject()! as RenderBox;
    final corner = alignBottom
        ? box.size.bottomRight(Offset.zero)
        : box.size.topRight(Offset.zero);
    return UiPopoverAnchor(
      box.localToGlobal(corner + Offset(dx, dy)),
      alignBottom: alignBottom,
    );
  }
}

/// 点击式弹层的宿主：[anchor] 非 null 时在应用浮层里画 [builder]。
/// 点弹层外面（吞掉这次点击）或按 Esc 调 [onDismiss]。
class UiPopover extends StatefulWidget {
  const UiPopover({
    super.key,
    required this.child,
    required this.anchor,
    required this.onDismiss,
    required this.builder,
  });

  final Widget child;
  final UiPopoverAnchor? anchor;
  final VoidCallback onDismiss;
  final WidgetBuilder builder;

  @override
  State<UiPopover> createState() => _UiPopoverState();
}

class _UiPopoverState extends State<UiPopover> {
  final _portal = OverlayPortalController();
  final _focus = FocusNode(debugLabel: 'ui-popover');
  FocusNode? _previousFocus;
  bool _branchDismissScheduled = false;

  /// 每打开一次加一；淡入只按这个重放，锚点挪动或宿主重建不重放。
  var _session = 0;

  @override
  void initState() {
    super.initState();
    // 浮层层常驻（不能在构建期间 show / hide）；关着时浮层里什么都不画。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _portal.show();
      if (widget.anchor != null) _requestPopoverFocus();
    });
  }

  @override
  void didUpdateWidget(covariant UiPopover oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 再次打开时提到最上层（多个浮层宿主、或大图查看器也在浮层里时，后打开的在上面）。
    if (oldWidget.anchor == null && widget.anchor != null) {
      _previousFocus = FocusManager.instance.primaryFocus;
      _session++;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _portal.show();
        if (widget.anchor != null) _requestPopoverFocus();
      });
    } else if (oldWidget.anchor != null && widget.anchor == null) {
      final previous = _previousFocus;
      _previousFocus = null;
      if (_focus.hasFocus &&
          previous != null &&
          previous.canRequestFocus &&
          previous.context?.mounted == true) {
        previous.requestFocus();
      }
    }
  }

  void _requestPopoverFocus() {
    if (!mounted || widget.anchor == null) return;
    if (!RetainedBranchViewport.isActive(context)) return;
    if (!_focus.hasFocus) {
      _previousFocus ??= FocusManager.instance.primaryFocus;
      _focus.requestFocus();
    }
  }

  @override
  void dispose() {
    _previousFocus = null;
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final branchActive = RetainedBranchViewport.isActive(context);
    if (!branchActive && widget.anchor != null && !_branchDismissScheduled) {
      _branchDismissScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _branchDismissScheduled = false;
        if (mounted &&
            widget.anchor != null &&
            !RetainedBranchViewport.isActive(context)) {
          widget.onDismiss();
        }
      });
    }
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) {
        final anchor = widget.anchor;
        if (anchor == null || !branchActive) return const SizedBox.shrink();
        final overlay = Overlay.of(context).context.findRenderObject();
        final point = overlay is RenderBox
            ? overlay.globalToLocal(anchor.point)
            : anchor.point;
        final reduce = MediaQuery.disableAnimationsOf(context);
        return Positioned.fill(
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (_) => widget.onDismiss(),
                  onSecondaryTapDown: (_) => widget.onDismiss(),
                ),
              ),
              CustomSingleChildLayout(
                delegate: UiPopoverLayout(
                  point,
                  alignBottom: anchor.alignBottom,
                  alignRight: anchor.alignRight,
                ),
                child: Focus(
                  focusNode: _focus,
                  autofocus: true,
                  onKeyEvent: (_, event) {
                    if ((event is KeyDownEvent || event is KeyRepeatEvent) &&
                        event.logicalKey == LogicalKeyboardKey.escape) {
                      final primary =
                          FocusManager.instance.primaryFocus?.context;
                      final editable =
                          primary?.widget is EditableText &&
                              primary is StatefulElement
                          ? primary.state as EditableTextState
                          : primary
                                ?.findAncestorStateOfType<EditableTextState>();
                      if (editable != null) {
                        final composing = editable.textEditingValue.composing;
                        if (composing.isValid && !composing.isCollapsed) {
                          return KeyEventResult.ignored;
                        }
                      }
                      widget.onDismiss();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: FocusTraversalGroup(
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(_session),
                      tween: Tween(begin: reduce ? 1 : 0, end: 1),
                      duration: const Duration(milliseconds: 140),
                      curve: Curves.easeOutCubic,
                      builder: (context, t, child) => Opacity(
                        opacity: t,
                        child: Transform.translate(
                          offset: Offset(-6 * (1 - t), 0),
                          child: child,
                        ),
                      ),
                      child: Builder(builder: widget.builder),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// 主菜单和子菜单共用同一套边界。point 是相对 Overlay 的位置。
class UiPopoverLayout extends SingleChildLayoutDelegate {
  const UiPopoverLayout(
    this.point, {
    this.alignBottom = false,
    this.alignRight = false,
  });
  static const margin = 4.0;
  final Offset point;
  final bool alignBottom;
  final bool alignRight;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(
        constraints.biggest,
      ).deflate(const EdgeInsets.all(margin));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final top = alignBottom ? point.dy - childSize.height : point.dy;
    final left = alignRight ? point.dx - childSize.width : point.dx;
    return Offset(
      left.clamp(
        margin,
        math.max(margin, size.width - childSize.width - margin),
      ),
      top.clamp(
        margin,
        math.max(margin, size.height - childSize.height - margin),
      ),
    );
  }

  @override
  bool shouldRelayout(UiPopoverLayout old) =>
      old.point != point ||
      old.alignBottom != alignBottom ||
      old.alignRight != alignRight;
}

/// 弹层外观：抬起底、1px 描边、圆角 12、外圈细线 + 三层投影。
/// 原型只有 `0 18px 48px` 一层大散影，压在图片上只剩一团灰雾、边缘发飘；
/// 这里改成：外圈 1px 半透明黑线（图片上也能看出边）、贴边影和中距影撑出利落的下沿，
/// 远影只保留一点抬起感。Flutter 的 blurRadius ≈ CSS 模糊 × 0.85。
///
/// [frosted] 为 true 且未开启高对比度模式时，切换为烟熏磨砂玻璃外观（实时模糊与轻度提饱和 +
/// 细边框与顶部微亮边）；高对比度或关闭磨砂时彻底卸载 `BackdropFilter` 回退实底。
class UiPopoverSurface extends StatelessWidget {
  const UiPopoverSurface({
    super.key,
    required this.child,
    this.width,
    this.padding = EdgeInsets.zero,
    this.radius = 12,
    this.color,
    this.frosted = false,
  });

  final Widget child;
  final double? width;
  final EdgeInsets padding;
  final double radius;
  final Color? color;
  final bool frosted;

  static ui.ImageFilter _frostedFilter({required bool dark}) {
    final saturation = dark ? 1.44 : 1.32;
    final inv = 1.0 - saturation;
    final r = 0.2126 * inv;
    final g = 0.7152 * inv;
    final b = 0.0722 * inv;
    return ui.ImageFilter.compose(
      outer: ui.ColorFilter.matrix(<double>[
        r + saturation,
        g,
        b,
        0,
        0,
        r,
        g + saturation,
        b,
        0,
        0,
        r,
        g,
        b + saturation,
        0,
        0,
        0,
        0,
        0,
        1,
        0,
      ]),
      inner: ui.ImageFilter.blur(
        sigmaX: 18,
        sigmaY: 18,
        tileMode: ui.TileMode.clamp,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final borderRadius = BorderRadius.circular(radius);
    final useFrosted = frosted && !MediaQuery.highContrastOf(context);
    final shadowStyle = useFrosted ? BlurStyle.outer : BlurStyle.normal;
    final shadows = [
      BoxShadow(
        color: Colors.black.withValues(alpha: c.dark ? .32 : .07),
        blurRadius: 40,
        offset: const Offset(0, 18),
        blurStyle: shadowStyle,
      ),
      BoxShadow(
        color: Colors.black.withValues(alpha: c.dark ? .36 : .12),
        blurRadius: 18,
        offset: const Offset(0, 8),
        blurStyle: shadowStyle,
      ),
      BoxShadow(
        color: Colors.black.withValues(alpha: c.dark ? .4 : .14),
        blurRadius: 5,
        offset: const Offset(0, 2),
        blurStyle: shadowStyle,
      ),
      BoxShadow(
        color: Colors.black.withValues(alpha: c.dark ? .5 : .08),
        spreadRadius: 1,
        blurStyle: shadowStyle,
      ),
    ];

    if (!useFrosted) {
      // 内容按圆角裁剪（底栏等自带底色的子组件不会在角上露出直角），描边画在内容上面。
      return Container(
        width: width,
        padding: padding + const EdgeInsets.all(1),
        clipBehavior: Clip.antiAlias,
        foregroundDecoration: BoxDecoration(
          borderRadius: borderRadius,
          border: Border.all(color: c.line),
        ),
        decoration: BoxDecoration(
          color: color ?? c.raised,
          borderRadius: borderRadius,
          boxShadow: shadows,
        ),
        child: Material(type: MaterialType.transparency, child: child),
      );
    }

    final fill = color ?? c.raised.withValues(alpha: c.dark ? .58 : .66);
    final borderColor = c.dark
        ? Colors.white.withValues(alpha: .15)
        : Colors.black.withValues(alpha: .11);
    final topHighlight = Colors.white.withValues(alpha: c.dark ? .18 : .92);

    // 外层绘投影，内层 ClipRRect 裁切 BackdropFilter 与内容，顶部微亮高光与描边画在前景层。
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: borderRadius, boxShadow: shadows),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: _frostedFilter(dark: c.dark),
          child: CustomPaint(
            foregroundPainter: _FrostedEdgePainter(
              radius: borderRadius,
              borderColor: borderColor,
              topHighlight: topHighlight,
            ),
            child: Container(
              width: width,
              padding: padding + const EdgeInsets.all(1),
              color: fill,
              child: Material(type: MaterialType.transparency, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _FrostedEdgePainter extends CustomPainter {
  const _FrostedEdgePainter({
    required this.radius,
    required this.borderColor,
    required this.topHighlight,
  });

  final BorderRadius radius;
  final Color borderColor;
  final Color topHighlight;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // 顶部微亮高光边，营造磨砂玻璃的微弱折射层次
    final hl = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0, 0.22],
        colors: [topHighlight, topHighlight.withValues(alpha: 0)],
      ).createShader(rect);
    canvas.drawRRect(radius.toRRect(rect.deflate(1.2)), hl);

    // 外圈 1px 细边框
    canvas.drawRRect(
      radius.toRRect(rect.deflate(.5)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = borderColor,
    );
  }

  @override
  bool shouldRepaint(_FrostedEdgePainter old) =>
      old.radius != radius ||
      old.borderColor != borderColor ||
      old.topHighlight != topHighlight;
}

/// 替代 Material `MenuController`，控制 [StudioAnchoredPopover] 的显隐。
class StudioPopoverController {
  VoidCallback? _open;
  VoidCallback? _close;
  VoidCallback? _toggle;
  bool Function()? _isOpen;

  bool get isOpen => _isOpen?.call() ?? false;
  void open() => _open?.call();
  void close() => _close?.call();
  void toggle() => _toggle?.call();

  void _attach({
    required VoidCallback open,
    required VoidCallback close,
    required VoidCallback toggle,
    required bool Function() isOpen,
  }) {
    _open = open;
    _close = close;
    _toggle = toggle;
    _isOpen = isOpen;
  }

  void _detach() {
    _open = null;
    _close = null;
    _toggle = null;
    _isOpen = null;
  }
}

/// 通用锚定弹层（替代裸 `MenuAnchor` 自定义面板）：自动按触发器位置弹出、
/// 视口内夹紧、点外部或按 Esc 即时关闭。
class StudioAnchoredPopover extends StatefulWidget {
  const StudioAnchoredPopover({
    super.key,
    required this.trigger,
    required this.popoverBuilder,
    this.controller,
    this.right = false,
    this.above = false,
    this.offset = const Offset(0, 5),
    this.enabled = true,
    this.onOpenChanged,
  });

  final Widget Function(BuildContext context, VoidCallback toggle, bool isOpen)
  trigger;
  final Widget Function(BuildContext context, VoidCallback close)
  popoverBuilder;
  final StudioPopoverController? controller;
  final bool right;
  final bool above;
  final Offset offset;
  final bool enabled;
  final ValueChanged<bool>? onOpenChanged;

  @override
  State<StudioAnchoredPopover> createState() => _StudioAnchoredPopoverState();
}

class _StudioAnchoredPopoverState extends State<StudioAnchoredPopover> {
  UiPopoverAnchor? _anchor;
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _attachController(widget.controller);
  }

  @override
  void didUpdateWidget(covariant StudioAnchoredPopover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._detach();
      _attachController(widget.controller);
    }
  }

  @override
  void dispose() {
    widget.controller?._detach();
    _focus.dispose();
    super.dispose();
  }

  void _attachController(StudioPopoverController? controller) {
    controller?._attach(
      open: _open,
      close: _close,
      toggle: _toggle,
      isOpen: () => _anchor != null,
    );
  }

  void _close() {
    if (_anchor == null) return;
    _focus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    setState(() => _anchor = null);
    widget.onOpenChanged?.call(false);
  }

  void _open() {
    if (!widget.enabled || !mounted) return;
    final ro = context.findRenderObject();
    if (ro is! RenderBox || !ro.hasSize) return;
    _focus.requestFocus();
    final screenH = MediaQuery.sizeOf(context).height;
    final topGlobal = ro.localToGlobal(Offset.zero).dy;
    final bottomGlobal = topGlobal + ro.size.height;
    final spaceBelow = screenH - bottomGlobal;
    final flipAbove =
        widget.above || (spaceBelow < 140 && topGlobal > spaceBelow);
    final corner = widget.right
        ? ro.size.bottomRight(Offset.zero)
        : ro.size.bottomLeft(Offset.zero);
    final target = flipAbove
        ? Offset(corner.dx + widget.offset.dx, -widget.offset.dy)
        : corner + widget.offset;
    setState(() {
      _anchor = UiPopoverAnchor(
        ro.localToGlobal(target),
        alignBottom: flipAbove,
        alignRight: widget.right,
      );
    });
    widget.onOpenChanged?.call(true);
  }

  void _toggle() {
    if (_anchor != null) {
      _close();
    } else {
      _open();
    }
  }

  @override
  Widget build(BuildContext context) => UiPopover(
    anchor: _anchor,
    onDismiss: _close,
    builder: (ctx) =>
        Focus(focusNode: _focus, child: widget.popoverBuilder(ctx, _close)),
    child: widget.trigger(context, _toggle, _anchor != null),
  );
}
