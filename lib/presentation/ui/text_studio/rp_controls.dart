import 'package:flutter/material.dart';
import '../../../core/utils/localization_extension.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_text.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_slider.dart';

/// Header actions stay outside the folding title hit area.
class RpSection extends StatelessWidget {
  const RpSection({
    super.key,
    required this.title,
    this.summary,
    required this.open,
    required this.toggle,
    this.actions = const [],
    required this.children,
  });
  final String title;
  final String? summary;
  final bool open;
  final VoidCallback toggle;
  final List<Widget> actions;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 10),
      decoration: BoxDecoration(
        color: c.card,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  expanded: open,
                  child: UiPressable(
                    onTap: toggle,
                    builder: (context, hover) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        spacing: 6,
                        children: [
                          UiGlyph(
                            open ? UiGlyphs.chevronDown : UiGlyphs.chevronRight,
                            color: hover ? c.ink : c.muted,
                            size: 13,
                          ),
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 3,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  title,
                                  style: UiText.sans(
                                    12.5,
                                    color: c.ink,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                if (summary != null)
                                  Text(
                                    summary!,
                                    style: UiText.sans(10.5, color: c.muted),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              ...actions,
            ],
          ),
          if (open) ...children,
        ],
      ),
    );
  }
}

class RpSelector<T> extends StatelessWidget {
  const RpSelector({
    super.key,
    required this.label,
    required this.options,
    required this.current,
    required this.name,
    required this.select,
  });
  final String label;
  final List<T> options;
  final T current;
  final String Function(T option) name;
  final ValueChanged<T> select;
  @override
  Widget build(BuildContext context) => UiAnchoredMenu(
    items: [
      for (final val in options)
        UiMenuItem(
          label: name(val),
          checked: current == val,
          onTap: () => select(val),
        ),
    ],
    trigger: (open) => UiBtn(
      size: UiBtnSize.small,
      tone: UiBtnTone.ghost,
      tooltip: label,
      onTap: open,
      children: [
        Flexible(
          child: Text(
            name(current),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const UiGlyph(UiGlyphs.chevronDown, size: 12),
      ],
    ),
  );
}

class RpAdjust extends StatelessWidget {
  const RpAdjust({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 1,
    this.suffix,
    this.trailing,
    this.active = true,
  });
  final String label;
  final double value, min, max;
  final String? suffix;
  final ValueChanged<double> onChanged;
  final Widget? trailing;
  final bool active;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final valueText = suffix ?? '${(value * 100).round()}%';
    return Row(
      spacing: 10,
      children: [
        SizedBox(
          width: 70,
          child: Tooltip(
            message: label,
            child: Text(
              label,
              style: UiText.sans(11.5, color: c.muted),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        Expanded(
          child: Semantics(
            label: label,
            value: valueText,
            slider: true,
            child: UiSlider(
              compact: true,
              activeColor: active ? c.goldInk : c.faint,
              value: (value.clamp(min, max) - min) / (max - min),
              divisions: ((max - min) * 100).round(),
              onChanged: (v) => onChanged(min + v * (max - min)),
            ),
          ),
        ),
        SizedBox(
          width: 42,
          child: Text(
            valueText,
            textAlign: TextAlign.right,
            style: UiText.mono(11, color: active ? c.ink : c.muted),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

Future<bool> confirmStageRemoval(
  BuildContext context,
  String item, {
  bool audio = false,
}) async {
  final l = context.l10n;
  return await showStudioDialog<bool>(
        context: context,
        builder: (ctx) => StudioDialogFrame(
          title: audio ? l.rpRemoveTrack : l.rpStageRemove,
          glyph: UiGlyphs.trash,
          danger: true,
          body: Text(item, style: UiText.sans(13, color: ctx.ui.muted)),
          actions: [
            StudioDialogBtn(
              label: l.common_cancel,
              onPressed: () => Navigator.pop(ctx),
            ),
            StudioDialogBtn(
              label: l.common_delete,
              tone: StudioDialogBtnTone.dangerSolid,
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ) ??
      false;
}

/// Keep names legible even on the 320 px inspector.
class RpAssetLine extends StatelessWidget {
  const RpAssetLine({
    super.key,
    required this.title,
    required this.leading,
    this.detail,
    this.active = false,
    this.onTap,
    this.actions = const [],
    this.more = const [],
  });
  final Widget leading;
  final String title;
  final String? detail;
  final VoidCallback? onTap;
  final bool active;
  final List<Widget> actions;
  final List<UiMenuItem> more;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final name = Row(
      spacing: 9,
      children: [
        leading,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: 3,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(
                  12,
                  color: active ? c.goldInk : c.ink,
                  weight: FontWeight.w600,
                ),
              ),
              if (detail?.isNotEmpty == true)
                Text(
                  detail!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(10.5, color: c.muted),
                ),
            ],
          ),
        ),
      ],
    );
    return Row(
      children: [
        Expanded(
          child: onTap == null
              ? name
              : UiPressable(
                  onTap: onTap,
                  builder: (context, hover) => DecoratedBox(
                    decoration: BoxDecoration(
                      color: hover ? c.hover : null,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: name,
                    ),
                  ),
                ),
        ),
        ...actions,
        if (more.isNotEmpty)
          UiAnchoredMenu(
            right: true,
            items: more,
            trigger: (open) => UiIconBox(
              glyph: UiGlyphs.more,
              size: 28,
              tooltip: context.l10n.localGallery_moreActions,
              onTap: open,
            ),
          ),
      ],
    );
  }
}
