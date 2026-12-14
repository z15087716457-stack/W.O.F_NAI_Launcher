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
  });
  final List<UiMenuItem> items;
  final Widget Function(VoidCallback open) trigger;
  final bool right;
  @override
  State<UiAnchoredMenu> createState() => _UiAnchoredMenuState();
}

class _UiAnchoredMenuState extends State<UiAnchoredMenu> {
  UiPopoverAnchor? anchor;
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
    final corner = widget.right
        ? box.size.bottomRight(Offset.zero)
        : box.size.bottomLeft(Offset.zero);
    setState(
      () => anchor = UiPopoverAnchor(
        box.localToGlobal(corner + const Offset(0, 5)),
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
      child: UiMenu(items: widget.items, onClose: _close),
    ),
    child: widget.trigger(_open),
  );
}
