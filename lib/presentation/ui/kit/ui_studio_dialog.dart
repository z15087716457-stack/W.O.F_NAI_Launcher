import '../../../core/utils/localization_extension.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui_colors.dart';
import 'ui_controls.dart';
import 'ui_glyph.dart';
import 'ui_popover.dart';
import 'ui_text.dart';

void showStudioNotice(BuildContext context, String message) {
  final c = context.ui;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message, style: UiText.sans(12, color: c.ink)),
        backgroundColor: c.raised,
        behavior: SnackBarBehavior.floating,
        width: (MediaQuery.sizeOf(context).width - 56).clamp(1.0, 390.0),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: c.border),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
}

/// 全站统一的 Studio Geist 弹窗展示入口：
/// 深色/浅色半透明遮罩 + 160ms easeOutCubic 淡入与轻缩放（遵循减少动态效果）。
Future<T?> showStudioDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) {
  final dark = context.ui.dark;
  final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: dark ? const Color(0x99000000) : const Color(0x730A0A0A),
    transitionDuration: reduce
        ? Duration.zero
        : const Duration(milliseconds: 150),
    pageBuilder: (dialogContext, _, _) => SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Material(
            type: MaterialType.transparency,
            child: Builder(builder: builder),
          ),
        ),
      ),
    ),
    transitionBuilder: (dialogContext, animation, _, child) {
      if (reduce ||
          (MediaQuery.maybeDisableAnimationsOf(dialogContext) ?? false)) {
        return child;
      }
      final t = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: t,
        child: ScaleTransition(
          scale: Tween(begin: .97, end: 1.0).animate(t),
          child: child,
        ),
      );
    },
  );
}

/// 统一 Geist 弹窗按钮语义。
enum StudioDialogBtnTone {
  /// 次要描边按钮（取消、常规动作）。
  normal,

  /// 黑白极简高对比主按钮（深色白底黑字 / 浅色黑底白字）。
  primary,

  /// 无边框幽灵按钮（低优先级动作，如“跳过此版本”）。
  ghost,

  /// 克制危险按钮（淡红底 + 红描边 + 红字）。
  danger,

  /// 实心危险按钮（极端破坏性动作）。
  dangerSolid,
}

/// 全站统一的 Geist 弹窗外壳：
/// 14px 圆角、1px 细描边、发丝标题/底栏分隔线、右上角关闭按钮、Esc 关闭。
class StudioDialogFrame extends StatelessWidget {
  const StudioDialogFrame({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.subtitleWidget,
    this.icon,
    this.glyph,
    this.danger = false,
    this.warning = false,
    this.headerTrailing,
    this.actions = const [],
    this.footerLeading,
    this.width = 468,
    this.maxHeight = 720,
    this.showCloseButton = true,
    this.showHeaderDivider = true,
    this.bodyPadding,
    this.onClose,
    this.closeTooltip,
  });

  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final IconData? icon;
  final String? glyph;
  final bool danger;
  final bool warning;
  final Widget? headerTrailing;
  final Widget body;
  final List<Widget> actions;
  final Widget? footerLeading;
  final double width;
  final double maxHeight;
  final bool showCloseButton;
  final bool showHeaderDivider;
  final EdgeInsets? bodyPadding;
  final VoidCallback? onClose;
  final String? closeTooltip;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final close = onClose ?? () => Navigator.of(context).maybePop();
    final screen = MediaQuery.sizeOf(context);
    final hasLeadingIcon = icon != null || glyph != null;
    final hasFooter = actions.isNotEmpty || footerLeading != null;

    final Color iconBg;
    final Color iconBorder;
    final Color iconColor;
    if (danger) {
      iconBg = c.error.withValues(alpha: c.dark ? .11 : .07);
      iconBorder = c.error.withValues(alpha: c.dark ? .34 : .28);
      iconColor = c.error;
    } else if (warning) {
      iconBg = c.amber.withValues(alpha: c.dark ? .12 : .09);
      iconBorder = c.amber.withValues(alpha: c.dark ? .34 : .28);
      iconColor = c.amber;
    } else {
      iconBg = c.control;
      iconBorder = c.border;
      iconColor = c.ink;
    }

    final hairline = c.border.withValues(alpha: c.dark ? .82 : .90);

    return Center(
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): close},
        child: FocusScope(
          child: Container(
            width: math.min(width, math.max(260, screen.width - 48)),
            constraints: BoxConstraints(
              maxHeight: math.min(maxHeight, math.max(200, screen.height - 48)),
            ),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: c.dark ? .52 : .14),
                  blurRadius: 46,
                  offset: const Offset(0, 18),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: c.dark ? .34 : .06),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      16,
                      14,
                      showHeaderDivider ? 13 : 4,
                    ),
                    decoration: showHeaderDivider
                        ? BoxDecoration(
                            border: Border(bottom: BorderSide(color: hairline)),
                          )
                        : null,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (hasLeadingIcon) ...[
                          Container(
                            width: 32,
                            height: 32,
                            margin: const EdgeInsets.only(top: 1, right: 11),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: iconBg,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: iconBorder),
                            ),
                            child: glyph != null
                                ? UiGlyph(glyph!, size: 16, color: iconColor)
                                : Icon(icon, size: 16, color: iconColor),
                          ),
                        ],
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                              top: hasLeadingIcon ? 0 : 2,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Semantics(
                                  header: true,
                                  child: Text(
                                    title,
                                    style: UiText.sans(
                                      14.5,
                                      weight: FontWeight.w600,
                                      color: c.ink,
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                                if (subtitleWidget != null) ...[
                                  const SizedBox(height: 3),
                                  DefaultTextStyle.merge(
                                    style: UiText.sans(
                                      12,
                                      color: c.muted,
                                      height: 1.45,
                                    ),
                                    child: subtitleWidget!,
                                  ),
                                ] else if (subtitle != null &&
                                    subtitle!.isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    subtitle!,
                                    style: UiText.sans(
                                      12,
                                      color: c.muted,
                                      height: 1.45,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (headerTrailing != null) ...[
                          const SizedBox(width: 8),
                          headerTrailing!,
                        ],
                        if (showCloseButton) ...[
                          const SizedBox(width: 6),
                          _StudioCloseButton(
                            tooltip: closeTooltip,
                            onTap: close,
                          ),
                        ],
                      ],
                    ),
                  ),
                  Flexible(
                    child: Padding(
                      padding:
                          bodyPadding ??
                          EdgeInsets.fromLTRB(
                            20,
                            showHeaderDivider ? 16 : 12,
                            20,
                            hasFooter ? 18 : 20,
                          ),
                      child: body,
                    ),
                  ),
                  if (hasFooter)
                    Container(
                      padding: const EdgeInsets.fromLTRB(20, 11, 20, 12),
                      decoration: BoxDecoration(
                        color: c.raised,
                        border: Border(top: BorderSide(color: hairline)),
                      ),
                      child: footerLeading == null
                          ? Align(
                              alignment: Alignment.centerRight,
                              child: Wrap(
                                alignment: WrapAlignment.end,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 8,
                                children: actions,
                              ),
                            )
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: DefaultTextStyle.merge(
                                    style: UiText.sans(
                                      11.5,
                                      color: c.faint,
                                      height: 1.4,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    child: footerLeading!,
                                  ),
                                ),
                                if (actions.isNotEmpty) ...[
                                  const SizedBox(width: 12),
                                  Flexible(
                                    flex: 0,
                                    child: Wrap(
                                      alignment: WrapAlignment.end,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: actions,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StudioCloseButton extends StatefulWidget {
  const _StudioCloseButton({required this.onTap, this.tooltip});
  final VoidCallback onTap;
  final String? tooltip;

  @override
  State<_StudioCloseButton> createState() => _StudioCloseButtonState();
}

class _StudioCloseButtonState extends State<_StudioCloseButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final btn = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _hover ? c.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: UiGlyph(
            UiGlyphs.close,
            size: 13,
            color: _hover ? c.ink : c.muted,
          ),
        ),
      ),
    );
    if (widget.tooltip == null || widget.tooltip!.isEmpty) return btn;
    return Tooltip(message: widget.tooltip!, child: btn);
  }
}

/// 统一 Geist 按钮：高 32（小号 28）、圆角 8（小号 7）；primary 为高对比黑白单色。
class StudioDialogBtn extends StatefulWidget {
  const StudioDialogBtn({
    super.key,
    this.label,
    this.child,
    this.icon,
    this.glyph,
    this.onPressed,
    this.tone = StudioDialogBtnTone.normal,
    this.small = false,
    this.loading = false,
    this.expand = false,
    this.tooltip,
  }) : assert(label != null || child != null);

  final String? label;
  final Widget? child;
  final IconData? icon;
  final String? glyph;
  final VoidCallback? onPressed;
  final StudioDialogBtnTone tone;
  final bool small;
  final bool loading;
  final bool expand;
  final String? tooltip;

  @override
  State<StudioDialogBtn> createState() => _StudioDialogBtnState();
}

class _StudioDialogBtnState extends State<StudioDialogBtn> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final enabled = widget.onPressed != null && !widget.loading;
    final h = widget.small ? 28.0 : 32.0;
    final radius = widget.small ? 7.0 : 8.0;
    final padH = widget.small ? 10.0 : 13.0;

    final (
      Color bg,
      Color border,
      Color fg,
      FontWeight weight,
    ) = switch (widget.tone) {
      StudioDialogBtnTone.primary => (
        _hover && enabled
            ? Color.lerp(c.ink, c.dark ? Colors.white : c.muted, .18)!
            : c.ink,
        c.ink,
        c.bg,
        FontWeight.w600,
      ),
      StudioDialogBtnTone.normal => (
        _hover && enabled ? c.hover : c.raised,
        _hover && enabled ? c.strong : c.border,
        c.ink,
        FontWeight.w500,
      ),
      StudioDialogBtnTone.ghost => (
        _hover && enabled ? c.hover : Colors.transparent,
        Colors.transparent,
        _hover && enabled ? c.ink : c.muted,
        FontWeight.w500,
      ),
      StudioDialogBtnTone.danger => (
        c.error.withValues(
          alpha: _hover && enabled
              ? (c.dark ? .18 : .13)
              : (c.dark ? .10 : .06),
        ),
        c.error.withValues(alpha: c.dark ? .36 : .30),
        c.error,
        FontWeight.w600,
      ),
      StudioDialogBtnTone.dangerSolid => (
        _hover && enabled ? Color.lerp(c.error, Colors.black, .08)! : c.error,
        c.error,
        c.onError,
        FontWeight.w600,
      ),
    };

    Widget body = Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? widget.onPressed : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            height: h,
            padding: EdgeInsets.symmetric(horizontal: padH),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: border),
            ),
            child: IconTheme.merge(
              data: IconThemeData(color: fg, size: widget.small ? 13 : 14),
              child: DefaultTextStyle.merge(
                style: UiText.sans(
                  widget.small ? 12 : 12.5,
                  weight: weight,
                  color: fg,
                  height: 1.2,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                child: Row(
                  mainAxisSize: widget.expand
                      ? MainAxisSize.max
                      : MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (widget.loading) ...[
                      SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: fg,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ] else if (widget.glyph != null) ...[
                      UiGlyph(
                        widget.glyph!,
                        size: widget.small ? 13 : 14,
                        color: fg,
                      ),
                      const SizedBox(width: 6),
                    ] else if (widget.icon != null) ...[
                      Icon(
                        widget.icon,
                        size: widget.small ? 13.5 : 14.5,
                        color: fg,
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (widget.child != null)
                      widget.child!
                    else
                      Text(widget.label!),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (!enabled) {
      body = Opacity(opacity: .42, child: body);
    }
    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      body = Tooltip(message: widget.tooltip!, child: body);
    }
    return body;
  }
}

/// 顶标签表单项：彻底取代 Material 浮动 labelText 蓝线挖槽。
class StudioField extends StatelessWidget {
  const StudioField({
    super.key,
    required this.label,
    required this.child,
    this.trailing,
    this.trailingWidget,
    this.help,
    this.error,
  });

  final String label;
  final String? trailing;
  final Widget? trailingWidget;
  final Widget child;
  final String? help;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(
                label,
                style: UiText.sans(12, weight: FontWeight.w500, color: c.ink),
              ),
            ),
            if (trailingWidget != null)
              trailingWidget!
            else if (trailing != null && trailing!.isNotEmpty)
              Text(trailing!, style: UiText.sans(11, color: c.faint)),
          ],
        ),
        const SizedBox(height: 6),
        child,
        if (error != null && error!.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(error!, style: UiText.sans(11.5, color: c.error, height: 1.45)),
        ] else if (help != null && help!.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(help!, style: UiText.sans(11.5, color: c.faint, height: 1.45)),
        ],
      ],
    );
  }
}

/// 统一 Geist 输入框：8px 圆角、克制中性亮边聚焦（零蓝框、零浮动挖槽、零灰底污染）。
class StudioTextField extends StatefulWidget {
  const StudioTextField({
    super.key,
    this.initialValue,
    this.controller,
    this.focusNode,
    this.hint,
    this.minLines = 1,
    this.maxLines = 1,
    this.autofocus = false,
    this.obscureText = false,
    this.mono = false,
    this.readOnly = false,
    this.enabled = true,
    this.error = false,
    this.height = 36,
    this.keyboardType,
    this.inputFormatters,
    this.prefix,
    this.suffix,
    this.onChanged,
    this.onSubmitted,
    this.onTapOutside,
    this.textInputAction,
  }) : assert(initialValue == null || controller == null);

  final String? initialValue;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hint;
  final int minLines;
  final int? maxLines;
  final bool autofocus;
  final bool obscureText;
  final bool mono;
  final bool readOnly;
  final bool enabled;
  final bool error;
  final double height;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final Widget? prefix;
  final Widget? suffix;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<PointerDownEvent>? onTapOutside;
  final TextInputAction? textInputAction;

  @override
  State<StudioTextField> createState() => _StudioTextFieldState();
}

class _StudioTextFieldState extends State<StudioTextField> {
  FocusNode? _ownedFocus;
  TextEditingController? _ownedController;
  var _hover = false;

  FocusNode get _focus => widget.focusNode ?? (_ownedFocus ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChange);
    if (widget.initialValue != null) {
      _ownedController = TextEditingController(text: widget.initialValue);
    }
  }

  @override
  void didUpdateWidget(covariant StudioTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _ownedFocus)?.removeListener(_onFocusChange);
      _focus.addListener(_onFocusChange);
    }
  }

  void _onFocusChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChange);
    _ownedFocus?.dispose();
    _ownedController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final focused = _focus.hasFocus && widget.enabled;
    final single = widget.maxLines == 1;
    final fillColor = c.dark ? const Color(0xFF121212) : c.card;
    final focusBorder = c.dark
        ? const Color(0xFF6E6E6E)
        : const Color(0xFF525252);
    final borderColor = widget.error
        ? c.error
        : focused
        ? focusBorder
        : (_hover && widget.enabled ? c.strong : c.border);

    final style = widget.mono
        ? UiText.mono(12, color: widget.enabled ? c.ink : c.muted, height: 1.55)
        : UiText.sans(13, color: widget.enabled ? c.ink : c.muted, height: 1.5);

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        constraints: BoxConstraints(minHeight: single ? widget.height : 0),
        padding: EdgeInsets.symmetric(horizontal: 11, vertical: single ? 0 : 9),
        alignment: single ? Alignment.centerLeft : null,
        decoration: BoxDecoration(
          color: widget.enabled ? fillColor : c.control.withValues(alpha: .55),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: borderColor),
          boxShadow: focused
              ? [
                  BoxShadow(
                    color: (widget.error ? c.error : c.ink).withValues(
                      alpha: c.dark ? .09 : .07,
                    ),
                    spreadRadius: 2.5,
                  ),
                ]
              : null,
        ),
        child: Row(
          crossAxisAlignment: single
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            if (widget.prefix != null) ...[
              widget.prefix!,
              const SizedBox(width: 8),
            ],
            Expanded(
              child: TextField(
                controller: widget.controller ?? _ownedController,
                focusNode: _focus,
                autofocus: widget.autofocus,
                obscureText: widget.obscureText,
                readOnly: widget.readOnly,
                enabled: widget.enabled,
                minLines: single ? 1 : widget.minLines,
                maxLines: widget.obscureText ? 1 : widget.maxLines,
                keyboardType: widget.keyboardType,
                inputFormatters: widget.inputFormatters,
                textInputAction: widget.textInputAction,
                style: style,
                cursorColor: c.ink,
                cursorWidth: 1.4,
                onChanged: widget.onChanged,
                onSubmitted: widget.onSubmitted,
                onTapOutside: widget.onTapOutside,
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  fillColor: Colors.transparent,
                  contentPadding: EdgeInsets.zero,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  focusedErrorBorder: InputBorder.none,
                  hintText: widget.hint,
                  hintStyle: style.copyWith(color: c.faint),
                ),
              ),
            ),
            if (widget.suffix != null) ...[
              const SizedBox(width: 8),
              widget.suffix!,
            ],
          ],
        ),
      ),
    );
  }
}

/// 自研 Geist 下拉选项模型。
@immutable
class StudioSelectOption<T> {
  const StudioSelectOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.leading,
    this.enabled = true,
  });

  final T value;
  final String label;
  final String? subtitle;
  final Widget? leading;
  final bool enabled;
}

/// 自研 Geist 下拉选择器：彻底替代裸 Material DropdownButton / DropdownButtonFormField。
/// 8px 圆角描边按钮 + 纤细下折线 + rootOverlay 对齐浮层菜单（弹窗内也可自由展开不裁切）。
class StudioSelect<T> extends StatefulWidget {
  const StudioSelect({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.placeholder,
    this.enabled = true,
    this.compact = false,
    this.height,
    this.maxMenuHeight = 260,
    this.leading,
    this.expand = true,
  });

  final T? value;
  final List<StudioSelectOption<T>> options;
  final ValueChanged<T>? onChanged;
  final String? placeholder;
  final bool enabled;
  final bool compact;
  final double? height;
  final double maxMenuHeight;
  final Widget? leading;
  final bool expand;

  @override
  State<StudioSelect<T>> createState() => _StudioSelectState<T>();
}

class _StudioSelectState<T> extends State<StudioSelect<T>> {
  final _triggerKey = GlobalKey();
  OverlayEntry? _entry;
  var _hover = false;

  bool get _open => _entry != null;

  @override
  void dispose() {
    _removeMenu();
    super.dispose();
  }

  void _removeMenu() {
    _entry?.remove();
    _entry = null;
  }

  void _closeMenu() {
    if (_entry == null) return;
    _removeMenu();
    if (mounted) setState(() {});
  }

  void _toggleMenu() {
    if (!widget.enabled || widget.onChanged == null || widget.options.isEmpty) {
      return;
    }
    if (_open) {
      _closeMenu();
      return;
    }
    final box = _triggerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final overlayState = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlayState.context.findRenderObject() as RenderBox?;
    if (overlayBox == null) return;

    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    final triggerRect = topLeft & box.size;
    final screen = overlayBox.size;

    _entry = OverlayEntry(
      builder: (_) => _StudioSelectOverlay<T>(
        triggerRect: triggerRect,
        screenSize: screen,
        options: widget.options,
        selectedValue: widget.value,
        maxMenuHeight: widget.maxMenuHeight,
        onDismiss: _closeMenu,
        onSelect: (val) {
          _closeMenu();
          widget.onChanged?.call(val);
        },
      ),
    );
    overlayState.insert(_entry!);
    setState(() {});
  }

  StudioSelectOption<T>? _findSelected() {
    for (final opt in widget.options) {
      if (opt.value == widget.value) return opt;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final enabled = widget.enabled && widget.onChanged != null;
    final selected = _findSelected();
    final isPlaceholder = selected == null;
    final displayText = selected?.label ?? widget.placeholder ?? '';
    final h = widget.height ?? (widget.compact ? 30.0 : 36.0);
    final fillColor = c.dark ? const Color(0xFF121212) : c.card;
    final focusBorder = c.dark
        ? const Color(0xFF6E6E6E)
        : const Color(0xFF525252);
    final borderColor = _open
        ? focusBorder
        : (_hover && enabled ? c.strong : c.border);

    Widget trigger = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: _triggerKey,
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? _toggleMenu : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          height: h,
          padding: EdgeInsets.symmetric(horizontal: widget.compact ? 9 : 11),
          decoration: BoxDecoration(
            color: !enabled
                ? c.control.withValues(alpha: .55)
                : (_hover ? c.raised : fillColor),
            borderRadius: BorderRadius.circular(widget.compact ? 7 : 8),
            border: Border.all(color: borderColor),
            boxShadow: _open
                ? [
                    BoxShadow(
                      color: c.ink.withValues(alpha: c.dark ? .09 : .07),
                      spreadRadius: 2.5,
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
            children: [
              if (selected?.leading != null) ...[
                selected!.leading!,
                const SizedBox(width: 7),
              ] else if (widget.leading != null) ...[
                widget.leading!,
                const SizedBox(width: 7),
              ],
              if (widget.expand)
                Expanded(
                  child: Text(
                    displayText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      widget.compact ? 12 : 13,
                      color: !enabled
                          ? c.faint
                          : (isPlaceholder ? c.faint : c.ink),
                    ),
                  ),
                )
              else
                Flexible(
                  child: Text(
                    displayText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      widget.compact ? 12 : 13,
                      color: !enabled
                          ? c.faint
                          : (isPlaceholder ? c.faint : c.ink),
                    ),
                  ),
                ),
              const SizedBox(width: 6),
              AnimatedRotation(
                turns: _open ? .5 : 0,
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: widget.compact ? 15 : 16,
                  color: _open ? c.ink : c.faint,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (!enabled) {
      trigger = Opacity(opacity: .55, child: trigger);
    }
    return trigger;
  }
}

class _StudioSelectOverlay<T> extends StatelessWidget {
  const _StudioSelectOverlay({
    required this.triggerRect,
    required this.screenSize,
    required this.options,
    required this.selectedValue,
    required this.maxMenuHeight,
    required this.onDismiss,
    required this.onSelect,
  });

  final Rect triggerRect;
  final Size screenSize;
  final List<StudioSelectOption<T>> options;
  final T? selectedValue;
  final double maxMenuHeight;
  final VoidCallback onDismiss;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final menuWidth = math.min(
      math.max(triggerRect.width, 168.0),
      screenSize.width - 16,
    );
    final spaceBelow = screenSize.height - triggerRect.bottom - 12;
    final spaceAbove = triggerRect.top - 12;
    final openUpward = spaceBelow < 160 && spaceAbove > spaceBelow;
    final effectiveMaxH = math.min(
      maxMenuHeight,
      math.max(96.0, openUpward ? spaceAbove - 5 : spaceBelow - 5),
    );
    final left = triggerRect.left
        .clamp(8.0, math.max(8.0, screenSize.width - menuWidth - 8))
        .toDouble();

    return Positioned.fill(
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): onDismiss},
        child: Focus(
          autofocus: true,
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (_) => onDismiss(),
                  onSecondaryTapDown: (_) => onDismiss(),
                ),
              ),
              Positioned(
                left: left,
                top: openUpward ? null : triggerRect.bottom + 5,
                bottom: openUpward
                    ? screenSize.height - triggerRect.top + 5
                    : null,
                width: menuWidth,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 120),
                  curve: Curves.easeOutCubic,
                  builder: (ctx, t, child) => Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0, (openUpward ? 4 : -4) * (1 - t)),
                      child: child,
                    ),
                  ),
                  child: UiPopoverSurface(
                    width: menuWidth,
                    radius: 10,
                    padding: const EdgeInsets.all(4),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: effectiveMaxH),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final opt in options)
                              _StudioSelectRow<T>(
                                option: opt,
                                selected: opt.value == selectedValue,
                                onTap: opt.enabled
                                    ? () => onSelect(opt.value)
                                    : null,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudioSelectRow<T> extends StatefulWidget {
  const _StudioSelectRow({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final StudioSelectOption<T> option;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<_StudioSelectRow<T>> createState() => _StudioSelectRowState<T>();
}

class _StudioSelectRowState<T> extends State<_StudioSelectRow<T>> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final enabled = widget.onTap != null;
    final bg = _hover && enabled
        ? c.hover
        : (widget.selected ? c.control : Colors.transparent);
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              if (widget.option.leading != null) ...[
                widget.option.leading!,
                const SizedBox(width: 7),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.option.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        12.5,
                        weight: widget.selected
                            ? FontWeight.w500
                            : FontWeight.w400,
                        color: enabled ? c.ink : c.faint,
                      ),
                    ),
                    if (widget.option.subtitle != null &&
                        widget.option.subtitle!.isNotEmpty)
                      Text(
                        widget.option.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(11, color: c.faint),
                      ),
                  ],
                ),
              ),
              if (widget.selected) ...[
                const SizedBox(width: 8),
                Icon(Icons.check_rounded, size: 14, color: c.ink),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 读取当前上下文是否关闭了动画（用于弹窗关闭后的资源释放时机判断）。
bool studioDialogReduceAnimations(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// 在弹窗退场动效结束后安全释放局部 [TextEditingController] 等资源；
/// 若开启减少动态效果（含 widget test）则立即在下一帧释放，避免遗留计时器。
void disposeAfterStudioDialog(
  List<ChangeNotifier> disposables, {
  required bool reduceAnimations,
}) {
  if (reduceAnimations) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final d in disposables) {
        d.dispose();
      }
    });
    return;
  }
  Future<void>.delayed(const Duration(milliseconds: 220), () {
    for (final d in disposables) {
      d.dispose();
    }
  });
}

/// 辅助函数：把已有的 [UiSegmented] 便捷配置为弹窗内撑满宽度的分段切换条。
Widget studioSegmented<T>({
  required List<T> values,
  required T selected,
  required String Function(T value) labelOf,
  required ValueChanged<T> onChanged,
  Widget? Function(T value)? iconOf,
  bool expand = true,
  double height = 34,
}) => UiSegmented<T>(
  values: values,
  selected: selected,
  labelOf: labelOf,
  iconOf: iconOf,
  onChanged: onChanged,
  expand: expand,
  height: height,
  bordered: true,
);

Future<bool> confirmStudioRemoval(BuildContext context, String name) =>
    confirmStudioAction(
      context,
      title: context.l10n.common_delete,
      message: context.l10n.common_deleteItemConfirm(name),
      glyph: UiGlyphs.trash,
      confirmLabel: context.l10n.common_delete,
    );

Future<bool> confirmStudioAction(
  BuildContext context, {
  required String title,
  required String message,
  required String glyph,
  required String confirmLabel,
}) async {
  final l = context.l10n;
  return await showStudioDialog<bool>(
        context: context,
        builder: (ctx) => StudioDialogFrame(
          title: title,
          glyph: glyph,
          danger: true,
          closeTooltip: l.common_close,
          body: Text(message, style: UiText.sans(13, color: ctx.ui.ink)),
          actions: [
            StudioDialogBtn(
              label: l.common_cancel,
              onPressed: () => Navigator.pop(ctx, false),
            ),
            StudioDialogBtn(
              label: confirmLabel,
              tone: StudioDialogBtnTone.dangerSolid,
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ) ??
      false;
}
