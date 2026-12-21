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
                child: UiMenu(
                  width: width,
                  maxHeight: maxHeight,
                  items: menuItems,
                  onClose: dismiss,
                  monochrome: monochrome,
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
