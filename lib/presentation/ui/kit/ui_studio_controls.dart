import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui_colors.dart';
import 'ui_controls.dart';
import 'ui_glyph.dart';
import 'ui_text.dart';

/// 纯黑白 Geist 勾选框（16×16、4px 圆角，支持三态与键盘 Space/Enter）。
class StudioCheckbox extends StatefulWidget {
  const StudioCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.tristate = false,
    this.size = 16,
    this.hitSize = 24,
    this.monochrome = true,
    this.semanticLabel,
  }) : assert(tristate || value != null);

  final bool? value;
  final ValueChanged<bool?>? onChanged;
  final bool tristate;
  final double size;
  final double hitSize;
  final bool monochrome;
  final String? semanticLabel;

  @override
  State<StudioCheckbox> createState() => _StudioCheckboxState();
}

class _StudioCheckboxState extends State<StudioCheckbox> {
  final _focus = FocusNode();
  var _hover = false;
  var _focused = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _toggle() {
    final cb = widget.onChanged;
    if (cb == null) return;
    _focus.requestFocus();
    if (!widget.tristate) {
      cb(!(widget.value ?? false));
      return;
    }
    switch (widget.value) {
      case false:
        cb(true);
      case true:
        cb(null);
      case null:
        cb(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final enabled = widget.onChanged != null;
    final checked = widget.value == true;
    final mixed = widget.value == null;
    final filled = checked || mixed;
    final activeBg = widget.monochrome ? c.ink : c.accent;
    final activeFg = widget.monochrome ? c.bg : c.onAccent;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final box = AnimatedContainer(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 120),
      width: widget.size,
      height: widget.size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: filled
            ? activeBg
            : (_hover && enabled ? c.hover : Colors.transparent),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: filled
              ? activeBg
              : (_focused && enabled
                    ? activeBg
                    : (_hover && enabled ? c.ink : c.strong)),
          width: _focused && enabled ? 1.6 : 1.3,
        ),
      ),
      child: checked
          ? UiGlyph(
              UiGlyphs.check,
              size: widget.size * 0.68,
              strokeWidth: 2.5,
              color: activeFg,
            )
          : mixed
          ? Container(
              width: widget.size * 0.54,
              height: 1.8,
              decoration: BoxDecoration(
                color: activeFg,
                borderRadius: BorderRadius.circular(1),
              ),
            )
          : null,
    );

    Widget result = Semantics(
      checked: checked,
      mixed: mixed,
      enabled: enabled,
      label: widget.semanticLabel,
      onTap: enabled ? _toggle : null,
      child: FocusableActionDetector(
        focusNode: _focus,
        enabled: enabled,
        mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _toggle();
              return null;
            },
          ),
        },
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: enabled ? _toggle : null,
            child: SizedBox(
              width: widget.hitSize < widget.size
                  ? widget.size
                  : widget.hitSize,
              height: widget.hitSize < widget.size
                  ? widget.size
                  : widget.hitSize,
              child: Center(child: box),
            ),
          ),
        ),
      ),
    );
    if (!enabled) {
      result = Opacity(opacity: .5, child: result);
    }
    return result;
  }
}

/// 勾选行（取代 Material `CheckboxListTile`）。
class StudioCheckRow extends StatefulWidget {
  const StudioCheckRow({
    super.key,
    required this.value,
    required this.onChanged,
    this.title,
    this.titleWidget,
    this.subtitle,
    this.subtitleWidget,
    this.leading,
    this.trailing,
    this.bordered = false,
    this.dense = false,
    this.padding,
    this.monochrome = true,
  }) : assert(title != null || titleWidget != null);

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? title;
  final Widget? titleWidget;
  final String? subtitle;
  final Widget? subtitleWidget;
  final Widget? leading;
  final Widget? trailing;
  final bool bordered;
  final bool dense;
  final EdgeInsetsGeometry? padding;
  final bool monochrome;

  @override
  State<StudioCheckRow> createState() => _StudioCheckRowState();
}

class _StudioCheckRowState extends State<StudioCheckRow> {
  var _hover = false;

  void _toggle() => widget.onChanged?.call(!widget.value);

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final enabled = widget.onChanged != null;
    final hasSub =
        widget.subtitleWidget != null ||
        (widget.subtitle != null && widget.subtitle!.isNotEmpty);
    final pad =
        widget.padding ??
        EdgeInsets.symmetric(
          horizontal: widget.bordered ? 10 : 6,
          vertical: widget.dense ? 6 : 8,
        );

    final bg = widget.bordered
        ? (_hover && enabled ? c.hover : c.panel)
        : (_hover && enabled ? c.hover : Colors.transparent);
    final borderColor = widget.bordered
        ? (_hover && enabled ? c.strong : c.line)
        : Colors.transparent;

    Widget row = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? _toggle : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: pad,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: widget.bordered ? Border.all(color: borderColor) : null,
          ),
          child: Row(
            crossAxisAlignment: hasSub
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              Padding(
                padding: EdgeInsets.only(top: hasSub ? 1 : 0),
                child: StudioCheckbox(
                  value: widget.value,
                  hitSize: 18,
                  monochrome: widget.monochrome,
                  onChanged: enabled ? (v) => widget.onChanged!(v ?? false) : null,
                ),
              ),
              if (widget.leading != null) ...[
                const SizedBox(width: 8),
                widget.leading!,
              ],
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    widget.titleWidget ??
                        Text(
                          widget.title!,
                          style: UiText.sans(
                            12.5,
                            weight: FontWeight.w500,
                            color: enabled ? c.ink : c.faint,
                          ),
                        ),
                    if (widget.subtitleWidget != null) ...[
                      const SizedBox(height: 2),
                      widget.subtitleWidget!,
                    ] else if (widget.subtitle != null &&
                        widget.subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.subtitle!,
                        style: UiText.sans(
                          11.5,
                          color: enabled ? c.muted : c.faint,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.trailing != null) ...[
                const SizedBox(width: 8),
                widget.trailing!,
              ],
            ],
          ),
        ),
      ),
    );
    if (!enabled) {
      row = Opacity(opacity: .58, child: row);
    }
    return row;
  }
}

/// 纯黑白可交互 Geist 开关（30×17，取代裸 Material `Switch`）。
class StudioSwitch extends StatefulWidget {
  const StudioSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.width = 30,
    this.height = 17,
    this.monochrome = true,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final double width;
  final double height;
  final bool monochrome;
  final String? semanticLabel;

  @override
  State<StudioSwitch> createState() => _StudioSwitchState();
}

class _StudioSwitchState extends State<StudioSwitch> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _toggle() {
    final cb = widget.onChanged;
    if (cb == null) return;
    _focus.requestFocus();
    cb(!widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final enabled = widget.onChanged != null;
    final activeBg = widget.monochrome ? c.ink : c.accent;
    final thumb = widget.monochrome ? c.bg : Colors.white;

    Widget sw = Semantics(
      toggled: widget.value,
      enabled: enabled,
      label: widget.semanticLabel,
      onTap: enabled ? _toggle : null,
      child: FocusableActionDetector(
        focusNode: _focus,
        enabled: enabled,
        mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _toggle();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: enabled ? _toggle : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: UiSwitch(
              value: widget.value,
              width: widget.width,
              height: widget.height,
              activeColor: activeBg,
              thumbColor: thumb,
            ),
          ),
        ),
      ),
    );
    if (!enabled) {
      sw = Opacity(opacity: .45, child: sw);
    }
    return sw;
  }
}

/// 开关行（取代 Material `SwitchListTile`）。
class StudioSwitchRow extends StatefulWidget {
  const StudioSwitchRow({
    super.key,
    required this.value,
    required this.onChanged,
    this.title,
    this.titleWidget,
    this.subtitle,
    this.subtitleWidget,
    this.leading,
    this.bordered = false,
    this.dense = false,
    this.padding,
    this.monochrome = true,
  }) : assert(title != null || titleWidget != null);

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? title;
  final Widget? titleWidget;
  final String? subtitle;
  final Widget? subtitleWidget;
  final Widget? leading;
  final bool bordered;
  final bool dense;
  final EdgeInsetsGeometry? padding;
  final bool monochrome;

  @override
  State<StudioSwitchRow> createState() => _StudioSwitchRowState();
}

class _StudioSwitchRowState extends State<StudioSwitchRow> {
  var _hover = false;

  void _toggle() => widget.onChanged?.call(!widget.value);

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final enabled = widget.onChanged != null;
    final pad =
        widget.padding ??
        EdgeInsets.symmetric(
          horizontal: widget.bordered ? 11 : 6,
          vertical: widget.dense ? 6 : 9,
        );
    final bg = widget.bordered
        ? (_hover && enabled ? c.hover : c.panel)
        : (_hover && enabled ? c.hover : Colors.transparent);

    Widget row = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? _toggle : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: pad,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: widget.bordered
                ? Border.all(color: _hover && enabled ? c.strong : c.line)
                : null,
          ),
          child: Row(
            children: [
              if (widget.leading != null) ...[
                widget.leading!,
                const SizedBox(width: 9),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    widget.titleWidget ??
                        Text(
                          widget.title!,
                          style: UiText.sans(
                            12.5,
                            weight: FontWeight.w500,
                            color: enabled ? c.ink : c.faint,
                          ),
                        ),
                    if (widget.subtitleWidget != null) ...[
                      const SizedBox(height: 2),
                      widget.subtitleWidget!,
                    ] else if (widget.subtitle != null &&
                        widget.subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.subtitle!,
                        style: UiText.sans(
                          11.5,
                          color: enabled ? c.muted : c.faint,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              StudioSwitch(
                value: widget.value,
                monochrome: widget.monochrome,
                onChanged: widget.onChanged,
              ),
            ],
          ),
        ),
      ),
    );
    if (!enabled) {
      row = Opacity(opacity: .58, child: row);
    }
    return row;
  }
}

/// 纯黑白单选卡（取代 `RadioListTile`，危险项保留克制红）。
class StudioRadioCard<T> extends StatefulWidget {
  const StudioRadioCard({
    super.key,
    required this.value,
    required this.groupValue,
    required this.onChanged,
    required this.title,
    this.subtitle,
    this.subtitleMaxLines,
    this.glyph,
    this.icon,
    this.leading,
    this.danger = false,
    this.enabled = true,
  });

  final T value;
  final T? groupValue;
  final ValueChanged<T>? onChanged;
  final String title;
  final String? subtitle;
  final int? subtitleMaxLines;
  final String? glyph;
  final IconData? icon;
  final Widget? leading;
  final bool danger;
  final bool enabled;

  @override
  State<StudioRadioCard<T>> createState() => _StudioRadioCardState<T>();
}

class _StudioRadioCardState<T> extends State<StudioRadioCard<T>> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final selected = widget.value == widget.groupValue;
    final active = widget.enabled && widget.onChanged != null;
    final accent = widget.danger ? c.error : c.ink;
    final bg = selected
        ? (widget.danger
              ? c.error.withValues(alpha: c.dark ? .12 : .07)
              : c.ink.withValues(alpha: c.dark ? .075 : .055))
        : (_hover && active ? c.hover : c.panel);
    final borderColor = selected
        ? (widget.danger
              ? c.error.withValues(alpha: c.dark ? .55 : .45)
              : c.ink)
        : (_hover && active ? c.strong : c.line);

    final iconBg = widget.danger
        ? c.error.withValues(alpha: c.dark ? .14 : .09)
        : (selected
              ? c.ink.withValues(alpha: c.dark ? .12 : .08)
              : c.control);
    final iconColor = !active
        ? c.faint
        : widget.danger
        ? c.error
        : (selected ? c.ink : c.muted);

    Widget? leading = widget.leading;
    if (leading == null && (widget.glyph != null || widget.icon != null)) {
      leading = Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: iconBg,
          borderRadius: BorderRadius.circular(7),
        ),
        child: widget.glyph != null
            ? UiGlyph(widget.glyph!, size: 15, color: iconColor)
            : Icon(widget.icon, size: 16, color: iconColor),
      );
    }

    Widget card = Semantics(
      inMutuallyExclusiveGroup: true,
      selected: selected,
      enabled: active,
      button: true,
      onTap: active ? () => widget.onChanged!(widget.value) : null,
      child: MouseRegion(
        cursor: active ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: active ? () => widget.onChanged!(widget.value) : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              children: [
                if (leading != null) ...[leading, const SizedBox(width: 11)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.title,
                        style: UiText.sans(
                          13,
                          weight: FontWeight.w600,
                          color: active ? c.ink : c.faint,
                        ),
                      ),
                      if (widget.subtitle != null &&
                          widget.subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          widget.subtitle!,
                          maxLines: widget.subtitleMaxLines,
                          overflow: widget.subtitleMaxLines != null
                              ? TextOverflow.ellipsis
                              : null,
                          style: UiText.sans(
                            11.5,
                            color: selected && widget.danger
                                ? c.error
                                : (active ? c.muted : c.faint),
                            height: 1.4,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 16,
                  height: 16,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? accent : c.strong,
                      width: 1.5,
                    ),
                  ),
                  child: AnimatedScale(
                    scale: selected ? 1 : 0,
                    duration: const Duration(milliseconds: 120),
                    curve: Curves.easeOutCubic,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: accent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!active) {
      card = Opacity(opacity: .58, child: card);
    }
    return card;
  }
}

/// 折叠手风琴（取代 Material `ExpansionTile`）。
/// 支持卡片样式（[bordered] 为 true）与无框嵌套样式（[bordered] 为 false，带左侧发丝引导线）。
class StudioDisclosure extends StatefulWidget {
  const StudioDisclosure({
    super.key,
    this.title,
    this.titleWidget,
    this.subtitle,
    this.subtitleWidget,
    this.meta,
    this.leading,
    this.trailing,
    this.initiallyExpanded = false,
    this.expanded,
    this.onExpansionChanged,
    this.enabled = true,
    this.bordered = true,
    this.dense = false,
    this.headerPadding,
    this.bodyPadding,
    required this.children,
  }) : assert(title != null || titleWidget != null);

  final String? title;
  final Widget? titleWidget;
  final String? subtitle;
  final Widget? subtitleWidget;
  final String? meta;
  final Widget? leading;
  final Widget? trailing;
  final bool initiallyExpanded;
  final bool? expanded;
  final ValueChanged<bool>? onExpansionChanged;
  final bool enabled;
  final bool bordered;
  final bool dense;
  final EdgeInsetsGeometry? headerPadding;
  final EdgeInsetsGeometry? bodyPadding;
  final List<Widget> children;

  @override
  State<StudioDisclosure> createState() => _StudioDisclosureState();
}

class _StudioDisclosureState extends State<StudioDisclosure> {
  late bool _open = widget.expanded ?? widget.initiallyExpanded;
  var _hover = false;

  bool get _isOpen => widget.expanded ?? _open;

  @override
  void didUpdateWidget(covariant StudioDisclosure oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.expanded != null && widget.expanded != _open) {
      _open = widget.expanded!;
    }
  }

  void _toggle() {
    if (!widget.enabled) return;
    final next = !_isOpen;
    if (widget.expanded == null) {
      setState(() => _open = next);
    }
    widget.onExpansionChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final open = _isOpen;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final dur = reduce ? Duration.zero : const Duration(milliseconds: 140);

    final headPad =
        widget.headerPadding ??
        (widget.bordered
            ? EdgeInsets.symmetric(
                horizontal: 12,
                vertical: widget.dense ? 7 : 9,
              )
            : EdgeInsets.symmetric(
                horizontal: 4,
                vertical: widget.dense ? 5 : 7,
              ));

    final header = MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? _toggle : null,
        child: Container(
          constraints: BoxConstraints(minHeight: widget.dense ? 32 : 38),
          padding: headPad,
          decoration: BoxDecoration(
            color: _hover && widget.enabled ? c.hover : Colors.transparent,
            borderRadius: widget.bordered ? null : BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              AnimatedRotation(
                turns: open ? 0.25 : 0,
                duration: dur,
                curve: Curves.easeOutCubic,
                child: UiGlyph(
                  UiGlyphs.chevronRight,
                  size: 13,
                  color: open ? c.ink : c.muted,
                ),
              ),
              const SizedBox(width: 7),
              if (widget.leading != null) ...[
                IconTheme.merge(
                  data: IconThemeData(size: 16, color: c.muted),
                  child: widget.leading!,
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    widget.titleWidget ??
                        Text(
                          widget.title!,
                          style: UiText.sans(
                            12.5,
                            weight: FontWeight.w600,
                            color: widget.enabled ? c.ink : c.faint,
                          ),
                        ),
                    if (widget.subtitleWidget != null) ...[
                      const SizedBox(height: 2),
                      DefaultTextStyle.merge(
                        style: UiText.sans(11.5, color: c.muted),
                        child: widget.subtitleWidget!,
                      ),
                    ] else if (widget.subtitle != null &&
                        widget.subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.subtitle!,
                        style: UiText.sans(11.5, color: c.muted),
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.meta != null && widget.meta!.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(widget.meta!, style: UiText.mono(11.5, color: c.faint)),
              ],
              if (widget.trailing != null) ...[
                const SizedBox(width: 8),
                widget.trailing!,
              ],
            ],
          ),
        ),
      ),
    );

    final body = AnimatedSize(
      duration: dur,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: open
          ? (widget.bordered
                ? Container(
                    width: double.infinity,
                    padding: widget.bodyPadding ?? const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: c.line)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: widget.children,
                    ),
                  )
                : Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(left: 10),
                    padding:
                        widget.bodyPadding ??
                        const EdgeInsets.fromLTRB(12, 6, 0, 4),
                    decoration: BoxDecoration(
                      border: Border(left: BorderSide(color: c.line)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: widget.children,
                    ),
                  ))
          : const SizedBox(width: double.infinity),
    );

    Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [header, body],
    );

    if (widget.bordered) {
      content = Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: c.panel,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: c.line),
        ),
        child: content,
      );
    }

    if (!widget.enabled) {
      content = Opacity(opacity: .55, child: content);
    }
    return content;
  }
}

/// 紧凑 Geist 微签（22px 高、5px 圆角，取代裸 Material `Chip`）。
class StudioTag extends StatefulWidget {
  const StudioTag({
    super.key,
    required this.label,
    this.mono = true,
    this.leading,
    this.onDeleted,
    this.danger = false,
    this.height = 22,
  });

  final String label;
  final bool mono;
  final Widget? leading;
  final VoidCallback? onDeleted;
  final bool danger;
  final double height;

  @override
  State<StudioTag> createState() => _StudioTagState();
}

class _StudioTagState extends State<StudioTag> {
  var _delHover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final fg = widget.danger ? c.error : c.muted;
    final bg = widget.danger
        ? c.error.withValues(alpha: c.dark ? .12 : .07)
        : c.raised;
    final border = widget.danger
        ? c.error.withValues(alpha: c.dark ? .35 : .28)
        : c.line;

    return Container(
      height: widget.height,
      padding: EdgeInsets.only(
        left: 7,
        right: widget.onDeleted != null ? 4 : 7,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.leading != null) ...[
            widget.leading!,
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: widget.mono
                  ? UiText.mono(11, color: fg)
                  : UiText.sans(11.5, color: widget.danger ? c.error : c.ink),
            ),
          ),
          if (widget.onDeleted != null) ...[
            const SizedBox(width: 3),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _delHover = true),
              onExit: (_) => setState(() => _delHover = false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onDeleted,
                child: Container(
                  width: 16,
                  height: 16,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _delHover ? c.hover : Colors.transparent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: UiGlyph(
                    UiGlyphs.close,
                    size: 9.5,
                    color: _delHover
                        ? (widget.danger ? c.error : c.ink)
                        : fg,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 纯黑白紧凑筛选页签（26px 高、6px 圆角，取代 `ChoiceChip`）。
class StudioFilterTab extends StatefulWidget {
  const StudioFilterTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.monochrome = true,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool monochrome;

  @override
  State<StudioFilterTab> createState() => _StudioFilterTabState();
}

class _StudioFilterTabState extends State<StudioFilterTab> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final activeBg = widget.monochrome ? c.ink : c.accent;
    final activeFg = widget.monochrome ? c.bg : c.onAccent;
    final bg = widget.selected
        ? activeBg
        : (_hover ? c.hover : Colors.transparent);
    final fg = widget.selected
        ? activeFg
        : (_hover ? c.ink : c.muted);

    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              widget.label,
              maxLines: 1,
              style: UiText.sans(
                12,
                weight: widget.selected ? FontWeight.w600 : FontWeight.w400,
                color: fg,
                height: 1.1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
