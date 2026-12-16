import 'package:flutter/material.dart';

import 'ui_menu.dart';
import 'ui_popover.dart';

/// Anchors menu actions to their trigger, including in a narrow rail.
class UiAnchoredMenu extends StatefulWidget {
  const UiAnchoredMenu({
    super.key,
    required this.items,
    required this.trigger,
    this.right = false,
    this.above = false,
    this.matchTriggerWidth = false,
  });
  final List<UiMenuItem> items;
  final Widget Function(VoidCallback open) trigger;
  final bool right, above;
  final bool matchTriggerWidth;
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
    _menuFocus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    setState(() => anchor = null);
  }

  void _open() {
    // Autofocus alone leaves Escape on the already-focused page underneath.
    _menuFocus.requestFocus();
    final box = context.findRenderObject()! as RenderBox;
    _width = widget.matchTriggerWidth ? box.size.width : UiMenu.defaultWidth;
    final corner = widget.right
        ? box.size.bottomRight(Offset.zero)
        : box.size.bottomLeft(Offset.zero);
    setState(
      () => anchor = UiPopoverAnchor(
        box.localToGlobal(
          widget.above ? Offset(corner.dx, -5) : corner + const Offset(0, 5),
        ),
        alignBottom: widget.above,
        alignRight: widget.right,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => UiPopover(
    anchor: anchor,
    onDismiss: _close,
    builder: (_) => Focus(
      focusNode: _menuFocus,
      child: UiMenu(width: _width, items: widget.items, onClose: _close),
    ),
    child: widget.trigger(_open),
  );
}
