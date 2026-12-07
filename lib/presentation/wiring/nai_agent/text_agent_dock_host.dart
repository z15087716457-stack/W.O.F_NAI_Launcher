import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/nai_agent/panel_layout.dart';
import '../../providers/nai_agent/nai_text_agent_provider.dart';
import '../../screens/generation/widgets/resize_handle.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import 'text_agent_wiring.dart';

/// 文本工坊专用的最右侧可拖拽 Text Agent 抽屉宿主：
/// - 展开时接管右上角窗口标题栏按钮预留（通过 [WindowChromeScope] 把左侧主区置为 `enabled: false`、保持 `draggable`）
/// - 宽度限制在 `340–640px`（默认 `420px`），拖拽结束后持久化至 `text-agent-data/settings.json`
/// - 收起时不挂载 `TextAgentWiring`，避免未开启时拉起子进程
class TextAgentDockHost extends ConsumerStatefulWidget {
  const TextAgentDockHost({super.key, required this.child});

  final Widget child;

  static const double minWidth = 340.0;
  static const double maxWidth = 640.0;
  static const double defaultWidth = 420.0;

  @override
  ConsumerState<TextAgentDockHost> createState() => _TextAgentDockHostState();
}

class _TextAgentDockHostState extends ConsumerState<TextAgentDockHost> {
  double? _dragWidth;

  double _resolveWidth(double available, double preferred) {
    final maxAllowed = math.min(
      TextAgentDockHost.maxWidth,
      math.max(TextAgentDockHost.minWidth, available - 520.0),
    );
    final base = preferred.isFinite && preferred >= TextAgentDockHost.minWidth
        ? preferred
        : TextAgentDockHost.defaultWidth;
    return base
        .clamp(math.min(TextAgentDockHost.minWidth, maxAllowed), maxAllowed)
        .toDouble();
  }

  void _commitWidth(double width) {
    final rounded = width.roundToDouble();
    if (ref.exists(textAgentControllerProvider)) {
      unawaited(
        ref
            .read(textAgentControllerProvider)
            .updateSettings({'panelWidth': rounded})
            .catchError((Object _) {}),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final expanded = ref.watch(textAgentDockExpandedProvider);
    if (!expanded) {
      return widget.child;
    }

    final storedWidth = ref
        .watch(textAgentUiPreferencesProvider)
        .settings
        .panelWidth;
    final parentChromeActive = WindowChromeScope.activeOf(context);
    final parentChromeDrag = WindowChromeScope.dragOf(context);
    final parentChromeHeight = WindowChromeScope.heightOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final effectiveWidth = _resolveWidth(
          constraints.maxWidth,
          _dragWidth ?? storedWidth,
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: parentChromeActive
                  ? WindowChromeScope(
                      enabled: false,
                      draggable: parentChromeDrag,
                      captionHeight: parentChromeHeight,
                      child: widget.child,
                    )
                  : widget.child,
            ),
            ResizeHandle(
              key: const Key('text-agent-resize'),
              width: AgentPanelLayout.handle,
              onDragStart: () => setState(() => _dragWidth = effectiveWidth),
              onDrag: (delta) {
                setState(() {
                  _dragWidth = _resolveWidth(
                    constraints.maxWidth,
                    (_dragWidth ?? effectiveWidth) - delta,
                  );
                });
              },
              onDragEnd: () {
                final committed = _dragWidth ?? effectiveWidth;
                setState(() => _dragWidth = null);
                _commitWidth(committed);
              },
              onDragCancel: () => setState(() => _dragWidth = null),
            ),
            SizedBox(
              key: const Key('text-agent-dock'),
              width: effectiveWidth,
              child: ClipRect(
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                  child: RepaintBoundary(
                    child: TextAgentWiring(
                      onClose: () =>
                          ref
                                  .read(textAgentDockExpandedProvider.notifier)
                                  .state =
                              false,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
