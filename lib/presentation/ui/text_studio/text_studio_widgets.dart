import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/scene_html_sanitizer.dart';
import '../../../data/models/text_studio/text_narrative_stage_parser.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../prompt_assistant/models/prompt_task_definitions.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../agent/agent_activity.dart' show AgentWorkingLine;
import '../agent/agent_contract.dart' show AgentWorkRole;
import '../kit/app_visibility_scope.dart';
import '../kit/ui_block_pill.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_inputs.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import 'scene_forge_icon.dart';
import 'text_codex_icons.dart';
import 'text_pixel_icon.dart';
import 'text_studio_character_workbench.dart';
import 'text_studio_composer_fx.dart';
import 'text_studio_context_ui.dart';
import 'text_studio_contract.dart';
import 'text_studio_deck_ui.dart';
import 'text_studio_dice_ui.dart';
import 'text_studio_engine_badge.dart';
import 'text_studio_markdown.dart';
import 'text_studio_proactive_ui.dart';
import '../writing_studio/writing_studio_icons.dart';
import 'text_studio_soundscape_panel.dart';
import 'text_studio_stage_ui.dart';
import 'text_studio_visual_panel.dart';
import 'text_studio_v2_dialogs.dart';

export 'text_studio_context_ui.dart' show formatTextStudioTokens;

part 'text_studio_story_sidebar.dart';
part 'text_studio_story_block.dart';
part 'text_studio_composer.dart';
part 'text_studio_inspector.dart';
part 'text_studio_board_widgets.dart';

/// 侧栏列表专用的克制单色微型开关（26×14，避免 10+ 个高饱和亮蓝大开关抢占视觉焦点）。
class _CompactMonoToggle extends StatelessWidget {
  const _CompactMonoToggle({required this.value});
  final bool value;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      width: 26,
      height: 14,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: value ? c.ink.withValues(alpha: c.dark ? .72 : .78) : c.control,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: value ? Colors.transparent : c.border,
          width: 0.8,
        ),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 140),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: value ? c.bg : c.muted,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

class _InlineMiniTag extends StatelessWidget {
  const _InlineMiniTag({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: selected ? c.raised : c.control.withValues(alpha: .7),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: selected ? c.strong : c.border),
        ),
        child: Text(
          label,
          style: UiText.sans(
            10,
            weight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? c.ink : c.muted,
          ),
        ),
      ),
    );
  }
}

// ==================== SHARED STUDIO PRIMITIVES ====================

/// 原型 `.st-field` 复刻：未聚焦无框纯底色，聚焦仅显示单层 1px 强调边框，彻底杜绝双层套框。
class TextStudioInputField extends StatefulWidget {
  const TextStudioInputField({
    super.key,
    required this.controller,
    this.hint,
    this.minLines = 1,
    this.maxLines = 1,
    this.mono = false,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String? hint;
  final int minLines;
  final int maxLines;
  final bool mono;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<TextStudioInputField> createState() => _TextStudioInputFieldState();
}

class _TextStudioInputFieldState extends State<TextStudioInputField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final multiline = widget.maxLines > 1 || widget.minLines > 1;
    final textStyle = widget.mono
        ? UiText.mono(12, color: c.ink, height: 1.5)
        : UiText.sans(12, color: c.ink, height: 1.55);

    return ListenableBuilder(
      listenable: _focus,
      builder: (context, child) {
        final focused = _focus.hasFocus;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: multiline
              ? const EdgeInsets.symmetric(horizontal: 9, vertical: 8)
              : const EdgeInsets.symmetric(horizontal: 9, vertical: 6.5),
          decoration: BoxDecoration(
            color: focused ? c.bg : c.control,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: focused ? c.accent : Colors.transparent),
          ),
          child: child,
        );
      },
      child: TextField(
        controller: widget.controller,
        focusNode: _focus,
        autofocus: widget.autofocus,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        style: textStyle,
        decoration: uiBareDecoration(
          hintText: widget.hint,
          hintStyle: textStyle.copyWith(color: c.faint),
        ),
      ),
    );
  }
}

class _LabeledDialogField extends StatelessWidget {
  const _LabeledDialogField({
    required this.label,
    required this.controller,
    this.autofocus = false,
  });

  final String label;
  final TextEditingController controller;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(label, style: UiText.sans(11.5, color: c.muted)),
        TextStudioInputField(controller: controller, autofocus: autofocus),
      ],
    );
  }
}

class _InspectorCard extends StatelessWidget {
  const _InspectorCard({
    super.key,
    required this.title,
    this.trailing,
    required this.child,
  });

  final String title;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(12, weight: FontWeight.w600, color: c.ink),
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 6), trailing!],
            ],
          ),
          child,
        ],
      ),
    );
  }
}

/// 精简原型滑杆（4px 圆槽 + 13px 实心圆钮，贴合原型视觉且无多余 Material 留白）。
class _ParamSlider extends StatelessWidget {
  const _ParamSlider({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final double step;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final ratio = ((value - min) / (max - min)).clamp(0.0, 1.0);

    double snap(double localX, double width) {
      final raw = min + (localX / width).clamp(0.0, 1.0) * (max - min);
      final stepped = ((raw - min) / step).round() * step + min;
      return stepped.clamp(min, max);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          children: [
            Text(label, style: UiText.sans(12, color: c.muted)),
            const Spacer(),
            Text(
              valueLabel,
              style: UiText.mono(12, weight: FontWeight.w600, color: c.ink),
            ),
          ],
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth.clamp(1.0, double.infinity);
            return MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => onChanged(snap(d.localPosition.dx, w)),
                onHorizontalDragUpdate: (d) =>
                    onChanged(snap(d.localPosition.dx, w)),
                child: SizedBox(
                  height: 16,
                  width: w,
                  child: CustomPaint(
                    painter: _MinimalSliderPainter(
                      ratio: ratio,
                      track: c.control,
                      thumb: c.ink,
                      thumbBorder: c.raised,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _MinimalSliderPainter extends CustomPainter {
  const _MinimalSliderPainter({
    required this.ratio,
    required this.track,
    required this.thumb,
    required this.thumbBorder,
  });

  final double ratio;
  final Color track;
  final Color thumb;
  final Color thumbBorder;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, cy - 2, size.width, 4),
        const Radius.circular(99),
      ),
      Paint()..color = track,
    );
    final cx = (6.5 + ratio * (size.width - 13)).clamp(6.5, size.width - 6.5);
    canvas.drawCircle(Offset(cx, cy), 6.5, Paint()..color = thumb);
    canvas.drawCircle(
      Offset(cx, cy),
      6.5,
      Paint()
        ..color = thumbBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _MinimalSliderPainter old) =>
      old.ratio != ratio ||
      old.track != track ||
      old.thumb != thumb ||
      old.thumbBorder != thumbBorder;
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: selected ? c.control : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: selected ? c.border : Colors.transparent),
        ),
        child: Text(
          label,
          style: UiText.sans(
            11,
            weight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? c.ink : c.muted,
          ),
        ),
      ),
    );
  }
}

class _HoverUnderlineTextButton extends StatefulWidget {
  const _HoverUnderlineTextButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  State<_HoverUnderlineTextButton> createState() =>
      _HoverUnderlineTextButtonState();
}

class _HoverUnderlineTextButtonState extends State<_HoverUnderlineTextButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Text(
            widget.label,
            style: UiText.sans(
              11,
              color: _hover ? c.ink : c.muted,
            ).copyWith(decoration: _hover ? TextDecoration.underline : null),
          ),
        ),
      ),
    );
  }
}

class _IconGhostButton extends StatelessWidget {
  const _IconGhostButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: 28,
          height: 28,
          child: Icon(icon, size: 15, color: c.muted),
        ),
      ),
    );
  }
}

class _OutlinedMiniButton extends StatelessWidget {
  const _OutlinedMiniButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: c.raised,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Icon(icon, size: 13.5, color: c.ink),
            Text(
              label,
              style: UiText.sans(12, weight: FontWeight.w500, color: c.ink),
            ),
          ],
        ),
      ),
    );
  }
}

class _GhostMiniButton extends StatefulWidget {
  const _GhostMiniButton({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  State<_GhostMiniButton> createState() => _GhostMiniButtonState();
}

class _GhostMiniButtonState extends State<_GhostMiniButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _hover ? c.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            widget.label,
            style: UiText.sans(
              12,
              weight: FontWeight.w500,
              color: _hover ? c.ink : c.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandMiniButton extends StatefulWidget {
  const _BrandMiniButton({
    super.key,
    this.icon,
    required this.label,
    this.shortcutHint,
    this.height = 30,
    required this.onTap,
  });

  final IconData? icon;
  final String label;
  final String? shortcutHint;
  final double height;
  final VoidCallback onTap;

  @override
  State<_BrandMiniButton> createState() => _BrandMiniButtonState();
}

class _BrandMiniButtonState extends State<_BrandMiniButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final bg = _hover ? Color.lerp(c.brand, Colors.white, .10)! : c.brand;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: widget.height,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              if (widget.icon != null)
                Icon(widget.icon, size: 15, color: c.onBrand),
              Text(
                widget.label,
                style: UiText.sans(
                  12.5,
                  weight: FontWeight.w600,
                  color: c.onBrand,
                ),
              ),
              if (widget.shortcutHint != null)
                Text(
                  widget.shortcutHint!,
                  style: UiText.mono(
                    10.5,
                    color: c.onBrand.withValues(alpha: .76),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TinyAction extends StatefulWidget {
  const _TinyAction({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.accent = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool accent;

  @override
  State<_TinyAction> createState() => _TinyActionState();
}

class _TinyActionState extends State<_TinyAction> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final color = widget.accent ? c.accent : (_hover ? c.ink : c.muted);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: _hover ? c.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 3,
            children: [
              if (widget.icon != null)
                Icon(widget.icon, size: 11.5, color: color),
              Text(
                widget.label,
                style: UiText.sans(11, weight: FontWeight.w500, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomPresetChip extends StatefulWidget {
  const _CustomPresetChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_CustomPresetChip> createState() => _CustomPresetChipState();
}

class _CustomPresetChipState extends State<_CustomPresetChip> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: widget.selected
                ? c.accent.withValues(alpha: .13)
                : (_hover ? c.hover : c.control),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: widget.selected
                  ? c.accent
                  : (_hover ? c.strong : c.border),
            ),
          ),
          child: Text(
            widget.label,
            style: UiText.sans(
              11,
              weight: widget.selected ? FontWeight.w600 : FontWeight.w500,
              color: widget.selected ? c.accent : (_hover ? c.ink : c.muted),
            ),
          ),
        ),
      ),
    );
  }
}

/// 世界书共享组挂载切换胶囊：采用克制单色明暗与微点表达选中态，避免与下方词条列表抢焦点。
class _SharedGroupToggleChip extends StatefulWidget {
  const _SharedGroupToggleChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeText,
    this.leadingCodexIcon,
    this.onTune,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? badgeText;
  final TextCodexIconKind? leadingCodexIcon;
  final VoidCallback? onTune;

  @override
  State<_SharedGroupToggleChip> createState() => _SharedGroupToggleChipState();
}

class _SharedGroupToggleChipState extends State<_SharedGroupToggleChip> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final edited = widget.badgeText != null && widget.badgeText!.isNotEmpty;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: widget.selected
                ? (c.dark ? const Color(0xFF232328) : c.control)
                : (_hover ? c.hover : c.panel),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: edited
                  ? const Color(0xFFE5A00D).withValues(alpha: 0.45)
                  : (widget.selected
                        ? c.strong
                        : (_hover ? c.strong.withValues(alpha: .7) : c.border)),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              if (widget.leadingCodexIcon != null)
                TextCodexIcon(
                  widget.leadingCodexIcon!,
                  size: 13.5,
                  color: widget.selected ? c.ink : c.faint,
                )
              else if (widget.selected)
                Container(
                  width: 5.5,
                  height: 5.5,
                  decoration: BoxDecoration(
                    color: c.ink.withValues(alpha: .86),
                    shape: BoxShape.circle,
                  ),
                ),
              Text(
                widget.label,
                style: UiText.sans(
                  11,
                  weight: widget.selected ? FontWeight.w500 : FontWeight.w400,
                  color: widget.selected ? c.ink : (_hover ? c.ink : c.muted),
                ),
              ),
              if (edited)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4.5,
                    vertical: 0.5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE5A00D).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    widget.badgeText!,
                    style: UiText.sans(
                      9.5,
                      weight: FontWeight.w600,
                      color: const Color(0xFFF5C76B),
                    ),
                  ),
                ),
              if (widget.onTune != null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onTune,
                  child: Icon(Icons.tune_rounded, size: 12, color: c.muted),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 统一思考条组件：收起态单行横向实时追尾（左侧渐隐），点击平滑展开后支持固定最大高度内部滚轮查阅与智能追底。
///
/// 同时复用于底部悬浮思考条（非保留思维链模式）与正文上方内联 Harness 过程头（保留思维链/工具模式）。
class TextStudioThinkingStrip extends StatefulWidget {
  const TextStudioThinkingStrip({
    super.key,
    required this.thinkingText,
    this.completed = false,
    this.initiallyExpanded = false,
    this.summaryBadge,
  });

  final String thinkingText;
  final bool completed;
  final bool initiallyExpanded;
  final String? summaryBadge;

  @override
  State<TextStudioThinkingStrip> createState() =>
      _TextStudioThinkingStripState();
}

class _TextStudioThinkingStripState extends State<TextStudioThinkingStrip> {
  final _hScroll = ScrollController();
  final _vScroll = ScrollController();
  late bool _expanded = widget.initiallyExpanded;
  bool _hover = false;
  bool _hOverflow = false;
  late bool _stickToBottom = !widget.completed;
  bool _programmaticScroll = false;

  @override
  void initState() {
    super.initState();
    _vScroll.addListener(_onVerticalScroll);
    _scheduleScrollSync(jumpVertical: _expanded && !widget.completed);
  }

  @override
  void didUpdateWidget(covariant TextStudioThinkingStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.thinkingText != widget.thinkingText) {
      _scheduleScrollSync(
        jumpVertical: _expanded && !widget.completed && _stickToBottom,
      );
    }
  }

  @override
  void dispose() {
    _vScroll.removeListener(_onVerticalScroll);
    _hScroll.dispose();
    _vScroll.dispose();
    super.dispose();
  }

  void _onVerticalScroll() {
    if (_programmaticScroll || !_vScroll.hasClients) return;
    final pos = _vScroll.position;
    final atBottom = (pos.maxScrollExtent - pos.pixels) <= 24.0;
    if (atBottom != _stickToBottom) {
      _stickToBottom = atBottom;
    }
  }

  void _scheduleScrollSync({required bool jumpVertical}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_expanded && _hScroll.hasClients) {
        final max = _hScroll.position.maxScrollExtent;
        final overflow = max > 1.0;
        if (overflow != _hOverflow) {
          setState(() => _hOverflow = overflow);
        }
        if (overflow && (_hScroll.offset - max).abs() > 0.5) {
          _hScroll.jumpTo(max);
        }
      }
      if (jumpVertical && _expanded && _vScroll.hasClients) {
        final max = _vScroll.position.maxScrollExtent;
        if ((_vScroll.offset - max).abs() > 0.5) {
          _programmaticScroll = true;
          try {
            _vScroll.jumpTo(max);
          } finally {
            _programmaticScroll = false;
          }
        }
      }
    });
  }

  void _toggleExpanded() {
    setState(() {
      _expanded = !_expanded;
      if (_expanded) {
        _stickToBottom = !widget.completed;
      }
    });
    _scheduleScrollSync(jumpVertical: _expanded && !widget.completed);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final singleLine = widget.thinkingText
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final fullText = widget.thinkingText.trim();
    final maxPanelHeight = math.min(
      240.0,
      math.max(120.0, MediaQuery.sizeOf(context).height * 0.35),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: _expanded || _hover
              ? c.strong.withValues(alpha: .55)
              : c.border,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _hover = true),
              onExit: (_) => setState(() => _hover = false),
              child: GestureDetector(
                key: const Key('text-studio-thinking-toggle'),
                behavior: HitTestBehavior.opaque,
                onTap: _toggleExpanded,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    spacing: 8,
                    children: [
                      if (!widget.completed)
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.6,
                            color: c.accent,
                          ),
                        )
                      else
                        Icon(
                          Icons.check_circle_outline_rounded,
                          size: 13.5,
                          color: c.ok,
                        ),
                      Text(
                        widget.completed
                            ? l.textStudio_thinkingDone
                            : l.textStudio_thinkingStatus,
                        style: UiText.sans(
                          11,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                      if (widget.summaryBadge case final badge?
                          when badge.trim().isNotEmpty)
                        Text(
                          '· $badge',
                          style: UiText.sans(11, color: c.muted),
                        ),
                      Expanded(
                        child: _expanded
                            ? const SizedBox.shrink()
                            : ShaderMask(
                                blendMode: BlendMode.dstIn,
                                shaderCallback: (bounds) {
                                  if (!_hOverflow || bounds.width <= 0) {
                                    return const LinearGradient(
                                      colors: [Colors.black, Colors.black],
                                    ).createShader(bounds);
                                  }
                                  final fadeStop = (26.0 / bounds.width).clamp(
                                    0.05,
                                    0.35,
                                  );
                                  return LinearGradient(
                                    colors: const [
                                      Colors.transparent,
                                      Colors.black,
                                      Colors.black,
                                    ],
                                    stops: [0.0, fadeStop, 1.0],
                                  ).createShader(bounds);
                                },
                                child: SingleChildScrollView(
                                  key: const Key(
                                    'text-studio-thinking-ticker-scroll',
                                  ),
                                  controller: _hScroll,
                                  scrollDirection: Axis.horizontal,
                                  physics: const NeverScrollableScrollPhysics(),
                                  child: Text(
                                    singleLine,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: UiText.sans(11, color: c.faint),
                                  ),
                                ),
                              ),
                      ),
                      Icon(
                        _expanded
                            ? Icons.keyboard_arrow_down_rounded
                            : Icons.keyboard_arrow_up_rounded,
                        size: 15,
                        color: _hover ? c.ink : c.faint,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _expanded
                  ? Container(
                      key: const Key('text-studio-thinking-expanded-body'),
                      decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: c.border)),
                        color: c.bg.withValues(alpha: c.dark ? .45 : .55),
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: maxPanelHeight),
                        child: Scrollbar(
                          controller: _vScroll,
                          thumbVisibility: true,
                          child: Listener(
                            onPointerSignal: (event) {
                              if (event is PointerScrollEvent &&
                                  event.scrollDelta.dy < 0) {
                                _stickToBottom = false;
                              }
                            },
                            child: SingleChildScrollView(
                              key: const Key(
                                'text-studio-thinking-body-scroll',
                              ),
                              controller: _vScroll,
                              padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
                              child: SelectionArea(
                                child: SizedBox(
                                  width: double.infinity,
                                  child: Text(
                                    fullText,
                                    style: UiText.sans(
                                      11.5,
                                      color: c.muted,
                                      height: 1.6,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

String _fmtTok(int tokens) => formatTextStudioTokens(tokens);

/// 流式生成光标：未出字等待态按标准编辑器节奏（~530ms）自然闪烁并贴齐行首，
/// 持续吐字时常亮跟随字尾；系统关闭动画时优雅定格不启动循环 Ticker。
class _StreamingCaret extends StatefulWidget {
  const _StreamingCaret({
    super.key,
    required this.color,
    required this.fontSize,
    required this.blinking,
    this.leadingGap = 0,
  });

  final Color color;
  final double fontSize;
  final bool blinking;
  final double leadingGap;

  @override
  State<_StreamingCaret> createState() => _StreamingCaretState();
}

class _StreamingCaretState extends State<_StreamingCaret>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;
  bool _still = false;

  void _sync() {
    final shouldBlink = widget.blinking && !_still;
    if (shouldBlink) {
      _ctrl ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1060),
      );
      if (!_ctrl!.isAnimating) {
        _ctrl!.repeat();
      }
    } else {
      _ctrl?.stop();
      _ctrl?.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(covariant _StreamingCaret oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.blinking != widget.blinking) {
      _sync();
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bar = Padding(
      padding: EdgeInsets.only(left: widget.leadingGap),
      child: Container(
        width: 2.0,
        height: (widget.fontSize * 1.12).clamp(14.0, 26.0),
        decoration: BoxDecoration(
          color: widget.color,
          borderRadius: BorderRadius.circular(1.0),
        ),
      ),
    );
    final ctrl = _ctrl;
    if (!widget.blinking || _still || ctrl == null) {
      return bar;
    }
    return AnimatedBuilder(
      animation: ctrl,
      builder: (_, child) =>
          Opacity(opacity: ctrl.value < 0.5 ? 1.0 : 0.0, child: child),
      child: bar,
    );
  }
}

String _formatRelativeTime(DateTime updatedAt) {
  final diff = DateTime.now().difference(updatedAt);
  if (diff.inMinutes < 2) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m';
  if (diff.inHours < 24) return '${diff.inHours}h';
  if (diff.inDays < 30) return '${diff.inDays}d';
  return '${updatedAt.month}/${updatedAt.day}';
}
