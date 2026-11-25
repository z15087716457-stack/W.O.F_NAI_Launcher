/// 跟随主题字体的文本选择工具栏（选中文字后的右键菜单）。
///
/// Flutter 自带的工具栏按钮会绕开主题字体：桌面的
/// [DesktopTextSelectionToolbarButton.text] 使用带 `inherit: false` 的
/// 常量样式，连 [DefaultTextStyle] 都不继承，于是右键菜单永远落到系统默认
/// 字体，用户在设置里选的字体对它无效。
/// [AdaptiveTextSelectionToolbar.buttonItems] 内部正是走这些命名构造，
/// 所以这里改为自己构造按钮，把字体显式补回去。
library;

import 'dart:math' as math;

import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';

typedef _SelectionToolbarSpace = ({
  Offset followerOrigin,
  Offset Function(Offset global) toOverlayLocal,
});

/// Flutter 的 `SelectionOverlay.showToolbar` 在 `CompositedTransformFollower` 上
/// 传入了 `-editableBox.localToGlobal(Offset.zero)` 来抵消输入框位置。
/// 当外层包着 `UiScale`（`Transform.scale`）时，Overlay 处于缩放后的局部坐标系，
/// 而 `localToGlobal` 与 `contextMenuAnchors` 都是未反算缩放的全局坐标，两者混用会
/// 让菜单锚点和边界夹紧整体偏移。这里把坐标系换回 Overlay 局部原点，确保任何界面
/// 缩放下菜单都紧贴鼠标且精确夹在窗口内。
_SelectionToolbarSpace _resolveSelectionToolbarSpace(
  BuildContext context,
  EditableTextState? editableTextState,
) {
  final overlay = Overlay.maybeOf(
    context,
    rootOverlay: true,
  )?.context.findRenderObject();
  if (overlay is! RenderBox || !overlay.hasSize) {
    return (followerOrigin: Offset.zero, toOverlayLocal: (global) => global);
  }
  final editableBox = editableTextState?.context.findRenderObject();
  if (editableBox is! RenderBox || !editableBox.hasSize) {
    return (
      followerOrigin: Offset.zero,
      toOverlayLocal: (global) => overlay.globalToLocal(global),
    );
  }
  final leaderGlobal = editableBox.localToGlobal(Offset.zero);
  final leaderLocal = overlay.globalToLocal(leaderGlobal);
  return (
    followerOrigin: leaderLocal - leaderGlobal,
    toOverlayLocal: (global) => overlay.globalToLocal(global),
  );
}

TextSelectionToolbarAnchors _toLocalAnchors(
  TextSelectionToolbarAnchors anchors,
  Offset Function(Offset global) toLocal,
) {
  final primary = toLocal(anchors.primaryAnchor);
  final secondary = anchors.secondaryAnchor == null
      ? null
      : toLocal(anchors.secondaryAnchor!);
  if (primary == anchors.primaryAnchor &&
      secondary == anchors.secondaryAnchor) {
    return anchors;
  }
  return TextSelectionToolbarAnchors(
    primaryAnchor: primary,
    secondaryAnchor: secondary,
  );
}

/// 用主题字体构建文本选择工具栏。
///
/// 容器仍交给 [AdaptiveTextSelectionToolbar] 按平台自适应，只接管按钮；
/// 传入 [editableTextState] 时同步修正 `UiScale` 下的 Overlay 局部坐标。
Widget buildThemedTextSelectionToolbar(
  BuildContext context, {
  required TextSelectionToolbarAnchors anchors,
  required List<ContextMenuButtonItem> buttonItems,
  EditableTextState? editableTextState,
}) {
  final space = editableTextState == null
      ? null
      : _resolveSelectionToolbarSpace(context, editableTextState);
  final resolvedAnchors = space == null
      ? anchors
      : _toLocalAnchors(anchors, space.toOverlayLocal);
  Widget toolbar = AdaptiveTextSelectionToolbar(
    anchors: resolvedAnchors,
    children: [
      for (var i = 0; i < buttonItems.length; i++)
        _themedToolbarButton(context, buttonItems[i]),
    ],
  );
  if (space != null && space.followerOrigin != Offset.zero) {
    toolbar = Transform.translate(offset: -space.followerOrigin, child: toolbar);
  }
  return toolbar;
}

/// 桌面式自定义选区操作条定位器：
/// 右键呼出时贴近光标向右下展开（不往上飞盖住前文），撞到右/底边时自动折回；
/// 键盘或无右键坐标呼出时优先落在选区下方，不足再翻到上方；全程兼容 `UiScale`。
class DesktopSelectionToolbarPositioner extends StatelessWidget {
  const DesktopSelectionToolbarPositioner({
    super.key,
    required this.editableTextState,
    required this.child,
  });

  final EditableTextState editableTextState;
  final Widget child;

  static const double _screenPadding = 8.0;
  static const double _anchorGap = 4.0;

  @override
  Widget build(BuildContext context) {
    final anchors = editableTextState.contextMenuAnchors;
    final fromPointer =
        editableTextState.renderEditable.lastSecondaryTapDownPosition != null;
    final space = _resolveSelectionToolbarSpace(context, editableTextState);
    final primary = space.toOverlayLocal(anchors.primaryAnchor);
    final secondary = anchors.secondaryAnchor == null
        ? null
        : space.toOverlayLocal(anchors.secondaryAnchor!);
    final topPadding = MediaQuery.paddingOf(context).top + _screenPadding;

    Widget layout = CustomSingleChildLayout(
      delegate: _DesktopSelectionMenuLayoutDelegate(
        primary: primary,
        secondary: secondary,
        fromPointer: fromPointer,
        screenPadding: _screenPadding,
        topPadding: topPadding,
        gap: _anchorGap,
      ),
      child: child,
    );
    if (space.followerOrigin != Offset.zero) {
      layout = Transform.translate(offset: -space.followerOrigin, child: layout);
    }
    return layout;
  }
}

class _DesktopSelectionMenuLayoutDelegate extends SingleChildLayoutDelegate {
  const _DesktopSelectionMenuLayoutDelegate({
    required this.primary,
    required this.secondary,
    required this.fromPointer,
    required this.screenPadding,
    required this.topPadding,
    required this.gap,
  });

  final Offset primary;
  final Offset? secondary;
  final bool fromPointer;
  final double screenPadding;
  final double topPadding;
  final double gap;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints.loose(
      constraints.biggest,
    ).deflate(EdgeInsets.fromLTRB(
      screenPadding,
      topPadding,
      screenPadding,
      screenPadding,
    ));
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final minX = screenPadding;
    final minY = topPadding;
    final maxX = math.max(minX, size.width - childSize.width - screenPadding);
    final maxY = math.max(minY, size.height - childSize.height - screenPadding);

    if (fromPointer) {
      final dx = primary.dx.clamp(minX, maxX);
      final belowY = primary.dy + gap;
      final dy = belowY + childSize.height <= size.height - screenPadding
          ? belowY.clamp(minY, maxY)
          : (primary.dy - gap - childSize.height).clamp(minY, maxY);
      return Offset(dx, dy);
    }

    final belowAnchor = secondary ?? primary;
    final dx = (belowAnchor.dx - childSize.width / 2).clamp(minX, maxX);
    final belowY = belowAnchor.dy + gap;
    final dy = belowY + childSize.height <= size.height - screenPadding
        ? belowY.clamp(minY, maxY)
        : (primary.dy - gap - childSize.height).clamp(minY, maxY);
    return Offset(dx, dy);
  }

  @override
  bool shouldRelayout(_DesktopSelectionMenuLayoutDelegate oldDelegate) {
    return primary != oldDelegate.primary ||
        secondary != oldDelegate.secondary ||
        fromPointer != oldDelegate.fromPointer ||
        screenPadding != oldDelegate.screenPadding ||
        topPadding != oldDelegate.topPadding ||
        gap != oldDelegate.gap;
  }
}

Widget _themedToolbarButton(BuildContext context, ContextMenuButtonItem item) {
  final label = AdaptiveTextSelectionToolbar.getButtonLabel(context, item);
  // Desktop toolbar defaults bypass the application's typography.
  return DesktopTextSelectionToolbarButton(
    onPressed: item.onPressed,
    child: Text(
      label,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodyMedium,
    ),
  );
}

/// 供 [EditableText.contextMenuBuilder] 直接使用的默认实现。
Widget themedContextMenuBuilder(
  BuildContext context,
  EditableTextState editableTextState,
) {
  return buildThemedTextSelectionToolbar(
    context,
    anchors: editableTextState.contextMenuAnchors,
    buttonItems: editableTextState.contextMenuButtonItems,
    editableTextState: editableTextState,
  );
}
