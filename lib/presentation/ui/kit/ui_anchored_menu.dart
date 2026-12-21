import 'package:flutter/material.dart';

import 'ui_menu.dart';
import 'ui_popover.dart';

/// Anchors menu actions to their trigger, including in a narrow rail.
class UiAnchoredMenu extends StatefulWidget {
  const UiAnchoredMenu({
    super.key,
    this.items = const [],
    this.itemsBuilder,
    required this.trigger,
    this.right = false,
    this.above = false,
    this.matchTriggerWidth = false,
    this.width = UiMenu.defaultWidth,
    this.maxHeight = 420,
    this.monochrome = false,
    this.enabled = true,
    this.offset = const Offset(0, 5),
    this.onOpened,
    this.onClosed,
  });
  final List<UiMenuItem> items;
  final List<UiMenuItem> Function()? itemsBuilder;
  final Widget Function(VoidCallback open) trigger;
  final bool right, above;
  final bool matchTriggerWidth;
  final double width;
  final double maxHeight;
  final bool monochrome;
  final bool enabled;
  final Offset offset;
  final VoidCallback? onOpened;
  final VoidCallback? onClosed;
  @override
  State<UiAnchoredMenu> createState() => _UiAnchoredMenuState();
}

class _UiAnchoredMenuState extends State<UiAnchoredMenu> {
  UiPopoverAnchor? anchor;
  double _width = UiMenu.defaultWidth;
  final _menuFocus = FocusNode();

  @override
  void dispose() {
    _menuFocus.dispose();
    super.dispose();
  }

  void _close() {
    if (anchor == null) return;
    _menuFocus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    setState(() => anchor = null);
    widget.onClosed?.call();
  }

  void _open() {
    if (!widget.enabled) return;
    final currentItems = widget.itemsBuilder?.call() ?? widget.items;
    if (currentItems.isEmpty) return;
    // Autofocus alone leaves Escape on the already-focused page underneath.
    _menuFocus.requestFocus();
    final box = context.findRenderObject()! as RenderBox;
    _width = widget.matchTriggerWidth
        ? (box.size.width > widget.width ? box.size.width : widget.width)
        : widget.width;
    final corner = widget.right
        ? box.size.bottomRight(Offset.zero)
        : box.size.bottomLeft(Offset.zero);
    final dy = widget.above ? -widget.offset.dy : widget.offset.dy;
    setState(
      () => anchor = UiPopoverAnchor(
        box.localToGlobal(
          widget.above
              ? Offset(corner.dx + widget.offset.dx, dy)
              : corner + Offset(widget.offset.dx, dy),
        ),
        alignBottom: widget.above,
        alignRight: widget.right,
      ),
    );
    widget.onOpened?.call();
  }

  @override
  Widget build(BuildContext context) => UiPopover(
    anchor: anchor,
    onDismiss: _close,
    builder: (_) => Focus(
      focusNode: _menuFocus,
      child: UiMenu(
        width: _width,
        maxHeight: widget.maxHeight,
        items: widget.itemsBuilder?.call() ?? widget.items,
        onClose: _close,
        monochrome: widget.monochrome,
      ),
    ),
    child: widget.trigger(_open),
  );
}
