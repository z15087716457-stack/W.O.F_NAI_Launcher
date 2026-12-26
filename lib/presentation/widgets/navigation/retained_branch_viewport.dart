import 'package:flutter/widgets.dart';

class _BranchActivityScope extends InheritedWidget {
  const _BranchActivityScope({required this.active, required super.child});
  final bool active;

  @override
  bool updateShouldNotify(_BranchActivityScope oldWidget) =>
      oldWidget.active != active;
}

/// Keeps an inactive route alive without laying it out for every window resize.
/// The branch receives the current viewport again as soon as it becomes active.
class RetainedBranchViewport extends StatefulWidget {
  const RetainedBranchViewport({
    super.key,
    required this.active,
    required this.child,
  });

  final bool active;
  final Widget child;

  /// Whether the enclosing [RetainedBranchViewport] is active. Defaults to true
  /// outside a branch viewport so standalone hosts stay visible and interactive.
  static bool isActive(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<_BranchActivityScope>()
            ?.active ??
        true;
  }

  @override
  State<RetainedBranchViewport> createState() => _RetainedBranchViewportState();
}

class _RetainedBranchViewportState extends State<RetainedBranchViewport> {
  BoxConstraints? _constraints;
  MediaQueryData? _media;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return _BranchActivityScope(
      active: widget.active,
      child: ExcludeFocus(
        excluding: !widget.active,
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (widget.active || _constraints == null) {
              _constraints = constraints;
              _media = media;
            }
            final viewport = _constraints!;
            return TickerMode(
              enabled: widget.active,
              child: ConstraintsTransformBox(
                alignment: Alignment.topLeft,
                constraintsTransform: (_) => viewport,
                child: MediaQuery(data: _media!, child: widget.child),
              ),
            );
          },
        ),
      ),
    );
  }
}
