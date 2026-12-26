import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui_menu.dart';
import 'ui_popover.dart';

/// 指针右键/命令式 Geist 菜单项（与 [showStudioContextMenu] 配套，取代裸 `showMenu`）。
@immutable
class StudioContextMenuItem<T> {
  const StudioContextMenuItem({
    required this.label,
    this.value,
    this.onTap,
    this.glyph,
    this.icon,
    this.leading,
    this.subtitle,
    this.wrapSubtitle = false,
    this.trailing,
    this.badge,
    this.checked = false,
    this.danger = false,
    this.divider = false,
    this.header = false,
    this.enabled = true,
    this.indent = 0,
    this.key,
  });

  final T? value;
  final String label;
  final VoidCallback? onTap;
  final String? glyph;
  final IconData? icon;
  final Widget? leading;
  final String? subtitle;
  final bool wrapSubtitle;
  final String? trailing;
  final String? badge;
  final bool checked;
  final bool danger;
  final bool divider;
  final bool header;
  final bool enabled;
  final double indent;
  final Key? key;
}

/// 根据组件 [context] 计算紧贴按钮下沿（或上沿）的全局锚点坐标。
Offset studioAnchorFromContext(
  BuildContext context, {
  bool alignRight = false,
  bool alignBottom = false,
  Offset offset = const Offset(0, 5),
}) {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return Offset.zero;
  final corner = alignBottom
      ? (alignRight ? box.size.topRight(Offset.zero) : Offset.zero)
      : (alignRight
            ? box.size.bottomRight(Offset.zero)
            : box.size.bottomLeft(Offset.zero));
  final delta = alignBottom ? Offset(offset.dx, -offset.dy) : offset;
  return box.localToGlobal(corner + delta);
}

/// 全站统一的命令式 Geist 弹出/右键菜单（彻底替代 `showMenu`）。
///
/// 返回选中的 [StudioContextMenuItem.value]；点菜单外或按 Esc 关闭返回 `null`。
Future<T?> showStudioContextMenu<T>({
  required BuildContext context,
  required Offset position,
  required List<StudioContextMenuItem<T>> items,
  double width = UiMenu.defaultWidth,
  double maxHeight = 420,
  bool alignRight = false,
  bool alignBottom = false,
  bool monochrome = true,
  bool useRootNavigator = true,
}) {
  if (items.isEmpty) return Future<T?>.value(null);
  final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: reduce
        ? Duration.zero
        : const Duration(milliseconds: 120),
    pageBuilder: (dialogContext, _, _) {
      void dismiss() {
        if (Navigator.of(dialogContext).canPop()) {
          Navigator.of(dialogContext).pop<T>(null);
        }
      }

      final overlay = Overlay.maybeOf(
        dialogContext,
        rootOverlay: useRootNavigator,
      )?.context.findRenderObject();
      final localPoint = overlay is RenderBox
          ? overlay.globalToLocal(position)
          : position;

      final menuItems = <UiMenuItem>[
        for (final it in items)
          UiMenuItem(
            key: it.key,
            label: it.label,
            glyph: it.glyph,
            icon: it.icon,
            leading: it.leading,
            subtitle: it.subtitle,
            wrapSubtitle: it.wrapSubtitle,
            trailing: it.trailing,
            badge: it.badge,
            checked: it.checked,
            danger: it.danger,
            divider: it.divider,
            header: it.header,
            enabled: it.enabled,
            indent: it.indent,
            keepOpen: true,
            onTap: () {
              if (Navigator.of(dialogContext).canPop()) {
                Navigator.of(dialogContext).pop<T>(it.value);
              }
              it.onTap?.call();
            },
          ),
      ];

      return _KeyboardStudioContextMenu(
        localPoint: localPoint,
        alignBottom: alignBottom,
        alignRight: alignRight,
        width: width,
        maxHeight: maxHeight,
        items: menuItems,
        onClose: dismiss,
        monochrome: monochrome,
      );
    },
    transitionBuilder: (dialogContext, animation, _, child) {
      if (reduce ||
          (MediaQuery.maybeDisableAnimationsOf(dialogContext) ?? false)) {
        return child;
      }
      final t = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (alignBottom ? 4 : -4) * (1 - t.value)),
          child: child,
        ),
      );
    },
  );
}

/// 命令式弹出自定义 Geist 弹层（取代用 `showMenu` 包裹单条自定义面板的旧写法）。
Future<T?> showStudioPopover<T>({
  required BuildContext context,
  required Offset position,
  required Widget Function(BuildContext dialogContext, VoidCallback close)
  builder,
  double? width,
  double radius = 10,
  EdgeInsets padding = EdgeInsets.zero,
  Color? color,
  bool alignRight = false,
  bool alignBottom = false,
  bool useRootNavigator = true,
}) {
  final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: reduce
        ? Duration.zero
        : const Duration(milliseconds: 120),
    pageBuilder: (dialogContext, _, _) {
      void dismiss() {
        if (Navigator.of(dialogContext).canPop()) {
          Navigator.of(dialogContext).pop<T>(null);
        }
      }

      final overlay = Overlay.maybeOf(
        dialogContext,
        rootOverlay: useRootNavigator,
      )?.context.findRenderObject();
      final localPoint = overlay is RenderBox
          ? overlay.globalToLocal(position)
          : position;

      return CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): dismiss},
        child: Focus(
          autofocus: true,
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (_) => dismiss(),
                  onSecondaryTapDown: (_) => dismiss(),
                ),
              ),
              CustomSingleChildLayout(
                delegate: UiPopoverLayout(
                  localPoint,
                  alignBottom: alignBottom,
                  alignRight: alignRight,
                ),
                child: UiPopoverSurface(
                  width: width,
                  radius: radius,
                  padding: padding,
                  color: color,
                  child: builder(dialogContext, dismiss),
                ),
              ),
            ],
          ),
        ),
      );
    },
    transitionBuilder: (dialogContext, animation, _, child) {
      if (reduce ||
          (MediaQuery.maybeDisableAnimationsOf(dialogContext) ?? false)) {
        return child;
      }
      final t = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (alignBottom ? 4 : -4) * (1 - t.value)),
          child: child,
        ),
      );
    },
  );
}

class _KeyboardStudioContextMenu extends StatefulWidget {
  const _KeyboardStudioContextMenu({
    required this.localPoint,
    required this.alignBottom,
    required this.alignRight,
    required this.width,
    required this.maxHeight,
    required this.items,
    required this.onClose,
    required this.monochrome,
  });

  final Offset localPoint;
  final bool alignBottom;
  final bool alignRight;
  final double width;
  final double maxHeight;
  final List<UiMenuItem> items;
  final VoidCallback onClose;
  final bool monochrome;

  @override
  State<_KeyboardStudioContextMenu> createState() =>
      _KeyboardStudioContextMenuState();
}

class _KeyboardStudioContextMenuState
    extends State<_KeyboardStudioContextMenu> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'StudioContextMenu');
  late final List<GlobalKey> _itemKeys = List.generate(
    widget.items.length,
    (_) => GlobalKey(),
  );
  late int _activeIndex;

  bool _isSelectable(int i) =>
      i >= 0 &&
      i < widget.items.length &&
      !widget.items[i].header &&
      widget.items[i].enabled;

  @override
  void initState() {
    super.initState();
    final checked = widget.items.indexWhere(
      (it) => it.checked && !it.header && it.enabled,
    );
    _activeIndex = checked;
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _scrollToActive() {
    if (_activeIndex < 0 || _activeIndex >= _itemKeys.length) return;
    final key = _itemKeys[_activeIndex];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = key.currentContext;
      if (ctx != null && mounted) {
        Scrollable.ensureVisible(ctx, alignment: 0.5, duration: Duration.zero);
      }
    });
  }

  void _move(int delta) {
    final selectable = [
      for (var i = 0; i < widget.items.length; i++)
        if (_isSelectable(i)) i,
    ];
    if (selectable.isEmpty) return;
    final pos = selectable.indexOf(_activeIndex);
    final nextPos = pos < 0
        ? (delta > 0 ? 0 : selectable.length - 1)
        : (pos + delta) % selectable.length;
    setState(() => _activeIndex = selectable[nextPos]);
    _scrollToActive();
  }

  void _jumpTo({required bool first}) {
    final selectable = [
      for (var i = 0; i < widget.items.length; i++)
        if (_isSelectable(i)) i,
    ];
    if (selectable.isEmpty) return;
    setState(() => _activeIndex = first ? selectable.first : selectable.last);
    _scrollToActive();
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      widget.onClose();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _move(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _move(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      _jumpTo(first: true);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      _jumpTo(first: false);
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter ||
            (key == LogicalKeyboardKey.space && _isSelectable(_activeIndex)))) {
      if (_isSelectable(_activeIndex)) {
        final item = widget.items[_activeIndex];
        if (!item.keepOpen) widget.onClose();
        item.onTap();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => widget.onClose(),
              onSecondaryTapDown: (_) => widget.onClose(),
            ),
          ),
          CustomSingleChildLayout(
            delegate: UiPopoverLayout(
              widget.localPoint,
              alignBottom: widget.alignBottom,
              alignRight: widget.alignRight,
            ),
            child: UiMenu(
              width: widget.width,
              maxHeight: widget.maxHeight,
              items: widget.items,
              onClose: widget.onClose,
              monochrome: widget.monochrome,
              activeIndex: _activeIndex >= 0 ? _activeIndex : null,
              itemKeys: _itemKeys,
            ),
          ),
        ],
      ),
    );
  }
}
