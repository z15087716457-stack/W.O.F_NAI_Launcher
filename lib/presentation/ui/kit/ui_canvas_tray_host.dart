import 'package:flutter/widgets.dart';

/// Supplies canvas anchor geometry for floating canvas-bottom trays whose
/// collapsed trigger sits beside the bottom-right action bar while the
/// expanded panel floats across the canvas above the bottom bars.
class UiCanvasTrayHost extends InheritedWidget {
  const UiCanvasTrayHost({
    super.key,
    required this.link,
    required this.size,
    required this.bottomInset,
    required this.hasSiblingActions,
    this.allowOverlay = true,
    required super.child,
  });

  final LayerLink link;
  final Size size;
  final double bottomInset;
  final bool hasSiblingActions;
  final bool allowOverlay;

  static UiCanvasTrayHost? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UiCanvasTrayHost>();

  @override
  bool updateShouldNotify(UiCanvasTrayHost oldWidget) =>
      link != oldWidget.link ||
      size != oldWidget.size ||
      bottomInset != oldWidget.bottomInset ||
      hasSiblingActions != oldWidget.hasSiblingActions ||
      allowOverlay != oldWidget.allowOverlay;
}
