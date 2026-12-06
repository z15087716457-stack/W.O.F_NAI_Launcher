import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Drag-only state. Updating this notifier never invalidates the page layout.
class DragPreviewController extends ValueNotifier<double?> {
  DragPreviewController() : super(null);

  double? _startWidth;
  double _delta = 0;
  double? _width;
  bool _willCollapse = false;

  /// Whether releasing the current drag should collapse the panel instead of
  /// resizing it.
  bool get willCollapse => _willCollapse;

  void start(double width, double position) {
    cancel();
    _startWidth = _width = width;
    _delta = 0;
    _willCollapse = false;
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
    value = position;
  }

  void move(
    double delta, {
    required double Function(double) resolve,
    required double Function(double) position,
    double? collapseThreshold,
    double collapseHysteresis = 28.0,
    double collapsePosition = 4.0,
  }) {
    final start = _startWidth;
    if (start == null) return;
    _delta += delta;
    final raw = start + _delta;
    if (collapseThreshold != null) {
      final limit = _willCollapse
          ? collapseThreshold + collapseHysteresis
          : collapseThreshold;
      if (raw <= limit) {
        _willCollapse = true;
        value = collapsePosition;
        return;
      }
      _willCollapse = false;
    }
    _width = resolve(raw);
    value = position(_width!);
  }

  /// Null also covers an Esc-cancelled gesture whose pointer is still down.
  double? finish() {
    final width = _width;
    final changed = width != _startWidth;
    cancel();
    return changed ? width : null;
  }

  KeyEventResult _onKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      cancel();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void cancel() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    _startWidth = _width = null;
    _willCollapse = false;
    value = null;
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    super.dispose();
  }
}

/// A permanent Stack child keeps the content's element/parent stable. Only the
/// isolated overlay rebuilds/layouts during moves; the page is not a listener.
class DragPreviewDivider extends StatelessWidget {
  const DragPreviewDivider({
    super.key,
    required this.controller,
    required this.color,
    this.collapseLabel,
  });

  final DragPreviewController controller;
  final Color color;
  final String? collapseLabel;

  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: RepaintBoundary(
      child: ValueListenableBuilder<double?>(
        valueListenable: controller,
        builder: (context, position, _) {
          if (position == null) return const SizedBox.expand();
          final collapsing = controller.willCollapse;
          return MouseRegion(
            cursor: SystemMouseCursors.resizeColumn,
            hitTestBehavior: HitTestBehavior.translucent,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: DragPreviewPainter(
                    position,
                    color.withValues(alpha: collapsing ? .95 : .8),
                    thickness: collapsing ? 3 : 2,
                  ),
                  child: const SizedBox.expand(),
                ),
                if (collapsing && collapseLabel != null)
                  Positioned(
                    left: position + 12,
                    top: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: Center(
                        child: Container(
                          key: const Key('drag-collapse-cue'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.inverseSurface,
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(
                              color: color.withValues(alpha: .65),
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x42000000),
                                blurRadius: 14,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Text(
                            collapseLabel!,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Theme.of(
                                context,
                              ).colorScheme.onInverseSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

class DragPreviewPainter extends CustomPainter {
  const DragPreviewPainter(this.position, this.color, {this.thickness = 2});
  final double position;
  final Color color;
  final double thickness;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Rect.fromLTWH(position - thickness / 2, 0, thickness, size.height),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(DragPreviewPainter oldDelegate) =>
      position != oldDelegate.position ||
      color != oldDelegate.color ||
      thickness != oldDelegate.thickness;
}
