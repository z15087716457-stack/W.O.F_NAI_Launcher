import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import 'ui_colors.dart';
import 'ui_text.dart';

/// 千分位。
String groupedNumber(int value) {
  final s = value.abs().toString();
  final b = StringBuffer(value < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

String contextTokens(int value) {
  if (value < 1000) return '$value';
  final million = value >= 1000000;
  final unit = million ? 1000000 : 1000;
  final amount = (value / unit)
      .toStringAsFixed(million ? 2 : 1)
      .replaceFirst(RegExp(r'\.?0+$'), '');
  return '$amount${million ? 'M' : 'k'}';
}

/// Shared window estimate. Session statistics and actions stay with the caller.
class UiContextUsage extends StatelessWidget {
  const UiContextUsage({
    super.key,
    required this.used,
    required this.limit,
    this.title,
    this.estimated = true,
    this.accent,
    this.groups = const [],
    this.threshold,
    this.emptyHint,
  });

  final int? used, limit;
  final String? title, emptyHint;
  final bool estimated;
  final Color? accent;
  final List<(String, int, Color)> groups;
  final double? threshold;

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final capacity = (limit ?? 0) > 0 ? limit : null;
    final tokens = used;
    final fraction = tokens != null && capacity != null
        ? tokens / capacity
        : null;
    final ratio = (fraction ?? 0.0).clamp(0.0, 1.0);
    final warning = ratio >= (threshold ?? .85);
    final ink = ratio >= .95
        ? c.error
        : warning
        ? c.warn
        : c.ink;
    final pct = fraction == null
        ? '—'
        : fraction > 0 && fraction < .001
        ? '<0.1%'
        : '${(fraction * 100).toStringAsFixed(fraction == 0 ? 0 : 1)}%';
    final remaining = fraction == null
        ? capacity == null
              ? l.contextWindowUnknown
              : l.ag_usageUnknown
        : l.ag_usageRemaining(groupedNumber(math.max(0, capacity! - tokens!)));
    final compact = [
      if (tokens != null) contextTokens(tokens) else '—',
      if (capacity != null) contextTokens(capacity).toUpperCase(),
    ].join(' / ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title ?? l.contextUsageTitle,
                style: UiText.sans(13, weight: FontWeight.w600, color: c.ink),
              ),
            ),
            if (estimated && tokens != null)
              Text(
                l.contextUsageEstimate,
                style: UiText.sans(11, color: c.muted),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              pct,
              style: UiText.mono(
                22,
                weight: FontWeight.w600,
                color: ink,
                height: 1.12,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Tooltip(
                message:
                    '${[tokens, capacity].whereType<int>().map(groupedNumber).join(" / ")} tokens',
                child: Text(
                  compact,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.mono(12, color: c.muted),
                ),
              ),
            ),
          ],
        ),
        if (fraction != null) ...[
          const SizedBox(height: 9),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: Container(
              height: 6,
              alignment: Alignment.centerLeft,
              color: c.border,
              child: LayoutBuilder(
                builder: (_, box) => Stack(
                  fit: StackFit.expand,
                  children: [
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: ratio == 0
                          ? 0
                          : math.max(ratio, 2 / box.maxWidth).clamp(0.0, 1.0),
                      child: warning || ratio >= .95
                          ? ColoredBox(color: ink)
                          : groups.isEmpty
                          ? ColoredBox(color: accent ?? c.accent)
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final (_, amount, color) in groups)
                                  if (amount > 0)
                                    Expanded(
                                      flex: amount,
                                      child: ColoredBox(color: color),
                                    ),
                              ],
                            ),
                    ),
                    if (threshold != null)
                      Positioned(
                        left: (box.maxWidth - 1) * threshold!,
                        width: 1,
                        top: 0,
                        bottom: 0,
                        child: ColoredBox(color: c.muted),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 7),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 6,
          runSpacing: 4,
          children: [
            Text(
              emptyHint ?? remaining,
              style: UiText.sans(11.5, color: c.muted),
            ),
            if (threshold != null)
              Text(
                '${l.textStudio_autoCompactToggle} ${(threshold! * 100).round()}%',
                style: UiText.sans(11.5, color: warning ? ink : c.muted),
              ),
          ],
        ),
      ],
    );
  }
}

class UiContextRow extends StatelessWidget {
  const UiContextRow(this.label, this.value, {super.key, this.color});
  final String label, value;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          if (color != null) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(label, style: UiText.sans(12, color: c.muted)),
          ),
          const SizedBox(width: 8),
          Text(value, style: UiText.mono(12, color: c.ink)),
        ],
      ),
    );
  }
}
