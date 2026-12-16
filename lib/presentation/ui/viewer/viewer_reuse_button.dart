import 'package:flutter/material.dart';

import '../kit/ui_colors.dart';
import '../kit/ui_text.dart';
import 'viewer_format.dart';

class ViewerReuseButton extends StatelessWidget {
  const ViewerReuseButton({
    super.key,
    required this.label,
    required this.shortcut,
    required this.onPressed,
    this.unavailable,
  });

  final String label;
  final String? unavailable;
  final SingleActivator? shortcut;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final hint = onPressed != null && shortcut != null
        ? viewerKeyLabels(shortcut!).join(' ')
        : unavailable;
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: c.ink,
        foregroundColor: c.panel,
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: onPressed,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: 7,
        children: [
          Flexible(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (hint != null)
            Flexible(
              child: Text(
                hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.mono(
                  11,
                  color: onPressed != null
                      ? c.panel.withValues(alpha: .7)
                      : c.muted,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
