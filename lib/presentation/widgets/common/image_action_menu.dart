import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';

import '../../ui/kit/ui_colors.dart';
import '../../ui/kit/ui_controls.dart';
import '../../ui/kit/ui_glyph.dart';
import '../../ui/kit/ui_popover.dart';
import '../../ui/kit/ui_text.dart';

/// A compact image menu shared by generated images and the local gallery.
/// Pure Geist popover menu with quick actions, cascading hover/tap submenus,
/// keyboard Escape dismissal, and viewport edge avoidance.
class ImageMenuAction<T> {
  const ImageMenuAction({
    this.key,
    required this.label,
    required this.icon,
    this.value,
    this.enabled = true,
    this.destructive = false,
    this.children = const [],
  });

  const ImageMenuAction.divider()
    : key = null,
      label = '',
      icon = Icons.more_horiz,
      value = null,
      enabled = false,
      destructive = false,
      children = const [];

  final Key? key;
  final String label;
  final IconData icon;
  final T? value;
  final bool enabled;
  final bool destructive;
  final List<ImageMenuAction<T>> children;
  bool get isDivider => label.isEmpty;
}

/// Optional visual overrides retained for caller compatibility.
class ImageActionMenuStyle {
  const ImageActionMenuStyle({
    this.menu,
    this.item,
    this.quickAction,
    this.iconSize,
    this.disabledColor,
  });

  final MenuStyle? menu;
  final ButtonStyle? item;
  final ButtonStyle? quickAction;
  final double? iconSize;
  final Color? disabledColor;
}

class ImageActionMenu {
  const ImageActionMenu._();

  static Future<T?> show<T>(
    BuildContext context, {
    required Offset position,
    required List<ImageMenuAction<T>> actions,
    List<ImageMenuAction<T>> quickActions = const [],
    double? width = 248,
    ImageActionMenuStyle? appearance,
  }) async {
    final overlay = Navigator.of(context).overlay!;
    final box = overlay.context.findRenderObject()! as RenderBox;
    final route = _ImageMenuRoute<T>(
      position: box.globalToLocal(position),
      actions: actions,
      quickActions: quickActions,
      width: width,
      appearance: appearance,
      barrierText: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    );
    final result = await Navigator.of(context).push<T>(route);
    await route.completed;
    return result;
  }
}

class _ImageMenuRoute<T> extends PopupRoute<T> {
  _ImageMenuRoute({
    required this.position,
    required this.actions,
    required this.quickActions,
    required this.width,
    required this.appearance,
    required this.barrierText,
  });

  final Offset position;
  final List<ImageMenuAction<T>> actions;
  final List<ImageMenuAction<T>> quickActions;
  final double? width;
  final ImageActionMenuStyle? appearance;
  final String barrierText;

  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  String get barrierLabel => barrierText;
  @override
  Duration get transitionDuration => Duration.zero;
  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => _ImageMenu<T>(route: this);
}

class _ImageMenu<T> extends StatefulWidget {
  const _ImageMenu({required this.route});
  final _ImageMenuRoute<T> route;

  @override
  State<_ImageMenu<T>> createState() => _ImageMenuState<T>();
}

class _ImageMenuState<T> extends State<_ImageMenu<T>> {
  final _rootKey = GlobalKey();
  final _menuKey = GlobalKey();
  final Map<int, GlobalKey> _rowKeys = {};
  bool _closing = false;
  int? _openSubmenuIndex;
  Rect? _submenuParentRect;
  Rect? _mainMenuRect;

  GlobalKey _keyForRow(int index) =>
      _rowKeys.putIfAbsent(index, () => GlobalKey());

  void _select(T? value) {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).pop(value);
  }

  void _openSubmenu(int index) {
    final rootBox = _rootKey.currentContext?.findRenderObject() as RenderBox?;
    final rowBox =
        _rowKeys[index]?.currentContext?.findRenderObject() as RenderBox?;
    final menuBox = _menuKey.currentContext?.findRenderObject() as RenderBox?;
    if (rootBox == null || rowBox == null || menuBox == null) return;
    final rowOrigin = rowBox.localToGlobal(Offset.zero, ancestor: rootBox);
    final menuOrigin = menuBox.localToGlobal(Offset.zero, ancestor: rootBox);
    setState(() {
      _openSubmenuIndex = index;
      _submenuParentRect = rowOrigin & rowBox.size;
      _mainMenuRect = menuOrigin & menuBox.size;
    });
  }

  void _closeSubmenu() {
    if (_openSubmenuIndex == null) return;
    setState(() {
      _openSubmenuIndex = null;
      _submenuParentRect = null;
    });
  }

  Widget _buildQuickRow(BuildContext context, List<ImageMenuAction<T>> items) {
    final c = context.ui;
    final iconSize = widget.route.appearance?.iconSize ?? 15;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        spacing: 4,
        children: [
          for (final action in items)
            Expanded(
              child: UiPressable(
                key: action.key,
                onTap: action.enabled ? () => _select(action.value) : null,
                builder: (context, hover) {
                  final fg = !action.enabled
                      ? (widget.route.appearance?.disabledColor ?? c.faint)
                      : (action.destructive ? c.error : c.ink);
                  return Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: hover ? c.control : Colors.transparent,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 6,
                      children: [
                        Icon(
                          action.icon,
                          size: iconSize,
                          color: !action.enabled
                              ? fg
                              : (action.destructive ? c.error : c.muted),
                        ),
                        Flexible(
                          child: Text(
                            action.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(12, color: fg),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildActionRow(
    BuildContext context,
    ImageMenuAction<T> action, {
    int? topLevelIndex,
    bool expandLabel = true,
  }) {
    final c = context.ui;
    if (action.isDivider) {
      return Container(
        height: 1,
        margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
        color: c.line,
      );
    }
    final hasChildren = action.children.isNotEmpty;
    final isSubmenuOpen =
        hasChildren &&
        topLevelIndex != null &&
        _openSubmenuIndex == topLevelIndex;
    final iconSize = widget.route.appearance?.iconSize ?? 15;
    final disabledColor = widget.route.appearance?.disabledColor ?? c.faint;

    Widget row = UiPressable(
      key: action.key,
      onTap: !action.enabled
          ? null
          : hasChildren && topLevelIndex != null
          ? () => _openSubmenu(topLevelIndex)
          : () => _select(action.value),
      builder: (context, hover) {
        final activeHover = hover || isSubmenuOpen;
        final fg = !action.enabled
            ? disabledColor
            : (action.destructive ? c.error : c.ink);
        final iconColor = !action.enabled
            ? disabledColor
            : (action.destructive ? c.error : c.muted);
        final bg = activeHover
            ? (action.destructive
                  ? c.error.withValues(alpha: c.dark ? .14 : .08)
                  : c.control)
            : Colors.transparent;
        final labelWidget = Text(
          action.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: UiText.sans(13, color: fg),
        );
        return Container(
          key: topLevelIndex != null ? _keyForRow(topLevelIndex) : null,
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisSize: expandLabel ? MainAxisSize.max : MainAxisSize.min,
            spacing: 10,
            children: [
              Icon(action.icon, size: iconSize, color: iconColor),
              if (expandLabel)
                Expanded(child: labelWidget)
              else
                Flexible(child: labelWidget),
              if (hasChildren)
                UiGlyph(
                  UiGlyphs.chevronRight,
                  size: 13,
                  color: action.enabled ? c.muted : disabledColor,
                ),
            ],
          ),
        );
      },
    );

    if (topLevelIndex != null) {
      row = MouseRegion(
        onEnter: (_) {
          if (hasChildren && action.enabled) {
            _openSubmenu(topLevelIndex);
          } else {
            _closeSubmenu();
          }
        },
        child: row,
      );
    }

    return row;
  }

  @override
  Widget build(BuildContext context) {
    final openSubmenu =
        _openSubmenuIndex != null &&
            _openSubmenuIndex! < widget.route.actions.length
        ? widget.route.actions[_openSubmenuIndex!]
        : null;
    final fixedWidth = widget.route.width;
    final hasQuick = widget.route.quickActions.isNotEmpty;
    final expandLabel = fixedWidth != null || hasQuick;

    Widget menuContent = Column(
      key: _menuKey,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: expandLabel
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.start,
      children: [
        if (hasQuick) ...[
          _buildQuickRow(context, widget.route.quickActions),
          Container(
            height: 1,
            margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            color: context.ui.line,
          ),
        ],
        for (final (i, action) in widget.route.actions.indexed)
          _buildActionRow(
            context,
            action,
            topLevelIndex: i,
            expandLabel: expandLabel,
          ),
      ],
    );

    if (!expandLabel) {
      menuContent = ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260),
        child: IntrinsicWidth(child: menuContent),
      );
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => _select(null),
      },
      child: Focus(
        autofocus: true,
        child: Stack(
          key: _rootKey,
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (_) => _select(null),
                onSecondaryTapDown: (_) => _select(null),
              ),
            ),
            CustomSingleChildLayout(
              delegate: UiPopoverLayout(widget.route.position),
              child: UiPopoverSurface(
                key: const Key('image-action-menu'),
                width: fixedWidth,
                radius: 10,
                padding: const EdgeInsets.all(5),
                child: menuContent,
              ),
            ),
            if (openSubmenu != null &&
                openSubmenu.children.isNotEmpty &&
                _submenuParentRect != null &&
                _mainMenuRect != null)
              CustomSingleChildLayout(
                delegate: _SubmenuLayout(
                  parentRow: _submenuParentRect!,
                  mainMenu: _mainMenuRect!,
                ),
                child: UiPopoverSurface(
                  key: const Key('image-action-submenu'),
                  width: 224,
                  radius: 10,
                  padding: const EdgeInsets.all(5),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final child in openSubmenu.children)
                        _buildActionRow(context, child),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SubmenuLayout extends SingleChildLayoutDelegate {
  const _SubmenuLayout({
    required this.parentRow,
    required this.mainMenu,
  });

  final Rect parentRow;
  final Rect mainMenu;
  static const _margin = 4.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(
        constraints.biggest,
      ).deflate(const EdgeInsets.all(_margin));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final openRight = mainMenu.right + childSize.width + _margin <= size.width;
    final rawLeft = openRight
        ? mainMenu.right
        : mainMenu.left - childSize.width;
    final left = rawLeft.clamp(
      _margin,
      math.max(_margin, size.width - childSize.width - _margin),
    );
    // Align first child item top with parent row top (accounting for 6px surface padding+border).
    final rawTop = parentRow.top - 6;
    final top = rawTop.clamp(
      _margin,
      math.max(_margin, size.height - childSize.height - _margin),
    );
    return Offset(left.toDouble(), top.toDouble());
  }

  @override
  bool shouldRelayout(_SubmenuLayout old) =>
      old.parentRow != parentRow || old.mainMenu != mainMenu;
}
