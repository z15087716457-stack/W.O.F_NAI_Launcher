part of 'style_lab_page.dart';

abstract final class _Icons {
  static const heart =
      'M20.84 4.61a5.5 5.5 0 0 0-7.78 0L12 5.67l-1.06-1.06a5.5 5.5 0 0 0-7.78 0 5.5 5.5 0 0 0 0 7.78L12 21.23l8.84-8.84a5.5 5.5 0 0 0 0-7.78Z';
  static const spark =
      'M10 3c1.3 6.6 2.5 8 8 9-5.5 1-6.7 2.6-8 9-1.2-6.4-2.4-8-8-9 5.6-1 6.8-2.4 8-9ZM19 2v6m-3-3h6M19 17v4m-2-2h4';
  static const layers = 'm12 2 10 5-10 5L2 7ZM2 12l10 5 10-5M2 17l10 5 10-5';
  static const sidebar =
      'M5 4h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V6q0-2 2-2ZM9 4v16';
  static const compare =
      'M9 4H5a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h4M15 4h4a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-4M12 2v20';
  static const zoom =
      'M18 10.5a7.5 7.5 0 1 1-15 0 7.5 7.5 0 1 1 15 0ZM16 16l5 5M7.5 10.5h6M10.5 7.5v6';
  static const compass =
      'M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0ZM16 8l-2.5 5.5L8 16l2.5-5.5Z';
  static const focus =
      'M3 8V5a2 2 0 0 1 2-2h3M16 3h3a2 2 0 0 1 2 2v3M3 16v3a2 2 0 0 0 2 2h3m8 0h3a2 2 0 0 0 2-2v-3M16 12a4 4 0 1 1-8 0 4 4 0 1 1 8 0Z';
  static const tune =
      'M3 6h4m4 0h10M3 12h10m4 0h4M3 18h6m4 0h8M8 4v4m8 2v4m-6 2v4';
  static const brush =
      'M9 15l-1-3 9-9a2.12 2.12 0 0 1 3 3l-8 10ZM9 15c-6-2-4 5-7 5 7 2 10-2 7-5Z';
  static const waves =
      'M2 8c6-6 14 6 20 0M2 13c6-6 14 6 20 0M2 18c6-6 14 6 20 0';
  static const books = 'M4 4v16M8 4v16M12 5v15m2-15 4-1 3 15-4 1Z';
}

// A managed StyleImage keeps its identity when the store moves its bytes
// to disk. Use that identity for both full-size and ResizeImage cache keys.
// External previews have no managed ID and are recreated from their paths.
ImageProvider _image(StyleImage image) =>
    image.id.isEmpty ? FileImage(File(image.path!)) : _LabImage(image);

class _LabImage extends ImageProvider<StyleImage> {
  const _LabImage(this.image);
  final StyleImage image;

  @override
  Future<StyleImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(image);

  @override
  ImageStreamCompleter loadImage(StyleImage key, ImageDecoderCallback decode) {
    final stream = MultiFrameImageStreamCompleter(
      codec: _decode(key, decode),
      scale: 1,
    );
    // ResizeImage evicts its own failures. Drop failed full-size decodes too.
    stream.addEphemeralErrorListener((_, _) {
      scheduleMicrotask(() {
        if (imageCache.statusForKey(key).pending) imageCache.evict(key);
      });
    });
    return stream;
  }

  Future<ui.Codec> _decode(StyleImage key, ImageDecoderCallback decode) async {
    final bytes = key.bytes;
    final buffer = bytes != null
        ? await ui.ImmutableBuffer.fromUint8List(bytes)
        : await ui.ImmutableBuffer.fromFilePath(key.path!);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      other is _LabImage && identical(other.image, image);

  @override
  int get hashCode => identityHashCode(image);
}

const _railWidth = 180;
ImageProvider _backdrop(StyleImage image) =>
    ResizeImage(_image(image), width: 160);

mixin _Controls<T extends StatefulWidget> on State<T> {
  UiColors get c => context.ui;
  AppLocalizations get l => context.l10n;
  void refresh(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Text txt(
    String text,
    double size, {
    bool bold = false,
    Color? color,
    int lines = 1,
    TextAlign? align,
  }) => Text(
    text,
    maxLines: lines,
    textAlign: align,
    overflow: TextOverflow.ellipsis,
    style: UiText.sans(
      size,
      color: color ?? c.labText,
      weight: bold ? FontWeight.w700 : FontWeight.w500,
    ),
  );

  Widget glyph(
    String path, {
    double size = 17,
    Color? color,
    bool filled = false,
    double strokeWidth = 1.65,
  }) => UiGlyph(
    path,
    size: size,
    color: color ?? c.labSub,
    filled: filled,
    strokeWidth: strokeWidth,
  );

  Widget divider() => Container(
    margin: const EdgeInsets.symmetric(horizontal: 9),
    width: 1,
    height: 18,
    color: c.labEdge,
  );

  Widget line() => Container(height: 1, color: c.labLine);

  List<BoxShadow> shadow({bool heavy = false}) => [
    BoxShadow(
      color: (c.dark ? Colors.black : c.labShade).withValues(
        alpha: heavy ? 0.28 : .10,
      ),
      offset: const Offset(0, 12),
      blurRadius: heavy ? 34 : 44,
    ),
  ];

  BoxDecoration surface({
    Color? color,
    double radius = 16,
    bool shadowed = false,
    Color? border,
  }) => BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    color: color ?? c.labBox,
    border: Border.all(color: border ?? c.labRim),
    boxShadow: shadowed ? shadow() : null,
  );

  Widget glass(Widget child) => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: c.labBox,
          border: Border.all(color: c.labRim),
          gradient: c.dark
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0x109bbdff), Colors.transparent],
                  stops: [0, .68],
                )
              : null,
          boxShadow: shadow(),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    ),
  );

  Widget keycap(String text, {bool primary = false}) => Container(
    height: 20,
    constraints: const BoxConstraints(minWidth: 20),
    padding: const EdgeInsets.symmetric(horizontal: 5),
    alignment: Alignment.center,
    decoration: surface(
      radius: 5,
      border: primary ? Colors.white38 : c.labEdge,
      color: primary ? Colors.white.withValues(alpha: .09) : Colors.transparent,
    ),
    child: txt(text, 11, color: primary ? Colors.white : c.labSub),
  );

  Widget hint(String? tip, Widget child) => tip == null
      ? child
      : Tooltip(
          message: tip,
          waitDuration: const Duration(milliseconds: 420),
          textStyle: UiText.sans(12, color: c.labText),
          decoration: surface(color: c.labMenu, radius: 9, shadowed: true),
          child: child,
        );

  Widget button({
    Key? key,
    required VoidCallback? on,
    String? text,
    String? icon,
    String? trailingIcon,
    String? tip,
    String? hot,
    bool filled = false,
    bool selected = false,
    bool primary = false,
    bool heart = false,
    bool arrow = false,
    double? width,
    double height = 36,
    double radius = 10,
    double font = 13,
    Color? color,
    Color? bg,
    Color? borderColor,
  }) {
    final fg =
        color ??
        (primary
            ? Colors.white
            : heart
            ? c.labHeart
            : selected
            ? c.labTint
            : text == null
            ? c.labSub
            : c.labInk);
    return hint(
      tip,
      Semantics(
        button: true,
        enabled: on != null,
        child: Opacity(
          opacity: on == null ? 0.44 : 1,
          child: UiPressable(
            key: key,
            onTap: on,
            builder: (context, over) {
              final ink = over && !primary && !heart && color == null
                  ? c.labText
                  : fg;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 125),
                width: width ?? (text == null ? height : null),
                height: height,
                padding: EdgeInsets.symmetric(
                  horizontal: text == null
                      ? 0
                      : height < 32
                      ? 8
                      : 13,
                ),
                decoration: BoxDecoration(
                  color: primary
                      ? null
                      : bg ??
                            (heart
                                ? c.labRose
                                : selected
                                ? c.labPick
                                : over
                                ? c.labHover
                                : filled
                                ? c.labBox
                                : Colors.transparent),
                  gradient: primary ? c.labPrimary : null,
                  borderRadius: BorderRadius.circular(radius),
                  border: filled || primary || borderColor != null
                      ? Border.all(
                          color:
                              borderColor ??
                              (over
                                  ? c.labTint
                                  : primary
                                  ? Colors.white12
                                  : c.labEdge),
                        )
                      : null,
                  boxShadow: primary
                      ? [
                          BoxShadow(
                            color: c.brand.withValues(alpha: over ? 0.25 : .14),
                            offset: const Offset(0, 6),
                            blurRadius: 18,
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: height < 32 ? 5 : 8,
                  children: [
                    if (icon != null)
                      glyph(
                        icon,
                        size: height >= 45
                            ? 20
                            : height < 32
                            ? 14
                            : 17,
                        color: ink,
                        filled: heart,
                      ),
                    if (text != null)
                      Flexible(
                        child: txt(
                          text,
                          font,
                          bold: primary || filled || selected || font >= 14,
                          color: ink,
                        ),
                      ),
                    if (trailingIcon != null)
                      glyph(trailingIcon, color: ink, size: 13),
                    if (arrow)
                      glyph(UiGlyphs.chevronDown, color: ink, size: 12),
                    if (hot != null) keycap(hot, primary: primary),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget segments(
    List<String> values,
    int index,
    ValueChanged<int> select, {
    List<String>? icons,
    List<String>? tips,
    List<int>? flexes,
    bool intrinsic = false,
    Color? activeFill,
    Color? activeColor,
    double height = 38,
    Color? trackColor,
  }) {
    Widget tab(int i, String value) => hint(
      tips?[i],
      UiPressable(
        onTap: () => select(i),
        builder: (context, over) {
          final chosen = index == i;
          final fg = chosen
              ? (activeColor ?? (c.dark ? c.labText : c.labTint))
              : c.labSub;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: EdgeInsets.symmetric(horizontal: intrinsic ? 8 : 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(height >= 40 ? 11 : 9),
              color: chosen
                  ? (activeFill ?? c.labChosen)
                  : over
                  ? c.labHover
                  : Colors.transparent,
              border: chosen && activeFill == null
                  ? Border.all(color: c.labLine)
                  : null,
              boxShadow: chosen && activeFill == null && !c.dark
                  ? [
                      const BoxShadow(
                        color: Colors.black12,
                        blurRadius: 5,
                        offset: Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: intrinsic ? MainAxisSize.min : MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 5,
              children: [
                if (icons != null)
                  glyph(
                    icons[i],
                    size: height >= 40 ? 16 : 14,
                    color: chosen ? (activeColor ?? c.labTint) : c.labSub,
                  ),
                if (intrinsic)
                  txt(
                    value,
                    height >= 40 ? 13.5 : 11.5,
                    color: fg,
                    bold: chosen,
                  )
                else
                  Flexible(
                    child: txt(
                      value,
                      height >= 40 ? 13.5 : 12,
                      color: fg,
                      bold: chosen,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
    return Container(
      height: height,
      padding: const EdgeInsets.all(3),
      decoration: surface(
        color: trackColor ?? c.labBox,
        radius: height >= 40 ? 15 : 12,
        shadowed: height >= 40,
      ),
      child: Row(
        mainAxisSize: intrinsic ? MainAxisSize.min : MainAxisSize.max,
        spacing: 2,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, value) in values.indexed)
            if (intrinsic)
              tab(i, value)
            else
              Expanded(flex: flexes?[i] ?? 1, child: tab(i, value)),
        ],
      ),
    );
  }

  Widget select<V>(
    Map<V, String> values,
    V selected,
    ValueChanged<V>? change, {
    bool inline = false,
  }) {
    final value = values[selected] ?? values.values.first;
    return _LabAnchoredMenu(
      compact: true,
      matchTriggerWidth: !inline,
      minWidth: inline ? 148 : 168,
      right: inline,
      items: [
        for (final e in values.entries)
          _LabMenuItem(
            label: e.value,
            checked: e.key == selected,
            onTap: () => change?.call(e.key),
          ),
      ],
      trigger: (open, isOpen) => UiPressable(
        onTap: change == null ? null : open,
        builder: (context, over) {
          final row = Row(
            mainAxisSize: inline ? MainAxisSize.min : MainAxisSize.max,
            spacing: 5,
            children: [
              Flexible(
                fit: inline ? FlexFit.loose : FlexFit.tight,
                child: txt(
                  value,
                  inline ? 12 : 13,
                  color: inline ? c.labTint : c.labInk,
                ),
              ),
              if (change != null) glyph(UiGlyphs.chevronDown, size: 13),
            ],
          );
          return inline
              ? row
              : Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  decoration: surface(
                    color: c.labField,
                    border: over || isOpen ? c.labTint : c.labLine,
                    radius: 9,
                  ),
                  child: row,
                );
        },
      ),
    );
  }

  Widget toggle(String label, bool value, ValueChanged<bool> on) => UiPressable(
    onTap: () => on(!value),
    builder: (context, over) => SizedBox(
      height: 31,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 7,
        children: [
          UiSwitch(value: value, activeColor: c.brand),
          Flexible(child: txt(label, 12, color: over ? c.labText : c.labSub)),
        ],
      ),
    ),
  );

  Widget field(
    String initial,
    ValueChanged<String> change, {
    String? placeholder,
    double height = 38,
    bool multi = false,
    bool focus = false,
    Key? key,
    bool enabled = true,
    TextAlign textAlign = TextAlign.start,
  }) {
    return TextFormField(
      key: key,
      initialValue: initial,
      onChanged: change,
      enabled: enabled,
      autofocus: focus,
      maxLines: multi ? null : 1,
      minLines: multi ? null : 1,
      expands: multi,
      textAlign: textAlign,
      style: UiText.sans(13.5, color: c.labInk, weight: FontWeight.w500),
      cursorColor: c.labTint,
      textAlignVertical: multi
          ? TextAlignVertical.top
          : TextAlignVertical.center,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: c.labField,
        hoverColor: Colors.transparent,
        hintText: placeholder,
        constraints: BoxConstraints.tightFor(height: height),
        hintStyle: UiText.sans(13, color: c.labSoft),
        contentPadding: EdgeInsets.all(multi ? 13 : 10),
        enabledBorder: border(c.labLine),
        focusedBorder: border(c.labTint),
        disabledBorder: border(c.labLine),
        border: border(c.labLine),
      ),
    );
  }

  OutlineInputBorder border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: BorderSide(color: color),
  );

  Widget picture(
    StyleImage image, {
    BoxFit fit = BoxFit.cover,
    double y = 0,
    int? cache,
  }) => Image(
    image: ResizeImage.resizeIfNeeded(cache, null, _image(image)),
    width: double.infinity,
    height: double.infinity,
    fit: fit,
    alignment: Alignment(0, y),
    errorBuilder: (_, e, s) => Center(child: glyph(UiGlyphs.image)),
  );

  Future<R?> modal<R>(Widget Function(BuildContext, StateSetter) builder) {
    return showStudioDialog<R>(
      context: context,
      builder: (context) => BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: StatefulBuilder(builder: builder),
      ),
    );
  }

  Widget popup(
    BuildContext ctx,
    String title,
    Widget body, {
    String? subtitle,
    String? icon,
    double width = 460,
    double? height,
    Widget? footer,
    Widget? leftFooter,
    bool showCancel = true,
    Widget? note,
  }) {
    final c = ctx.ui;
    return Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: surface(
        color: c.labFloat,
        radius: 21,
        border: c.labEdge,
        shadowed: true,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 15, 14, 15),
            child: Row(
              spacing: 10,
              children: [
                if (icon != null)
                  Container(
                    width: 33,
                    height: 33,
                    decoration: BoxDecoration(
                      color: c.labPick,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Center(child: glyph(icon, color: c.labTint)),
                  ),
                if (subtitle == null)
                  Expanded(child: txt(title, 18, bold: true))
                else ...[
                  txt(title, 18, bold: true),
                  Expanded(child: txt(subtitle, 12, color: c.labSoft)),
                ],
                button(
                  on: () => Navigator.pop(ctx),
                  icon: UiGlyphs.close,
                  tip: l.wlClose,
                ),
              ],
            ),
          ),
          line(),
          Flexible(
            fit: height == null ? FlexFit.loose : FlexFit.tight,
            child: body,
          ),
          if (footer != null || leftFooter != null) ...[
            line(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
              child: Row(
                spacing: 10,
                children: [
                  if (leftFooter != null) ...[
                    leftFooter,
                    const Spacer(),
                  ] else if (note != null)
                    Expanded(child: note)
                  else
                    const Spacer(),
                  if (showCancel)
                    button(
                      on: () => Navigator.pop(ctx),
                      text: l.common_cancel,
                      filled: true,
                      height: 38,
                    ),
                  if (footer != null) footer,
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Pure-color 5-bar signal meter for block frequency (amber low, slate mid, blue high).
class _SignalBars extends StatelessWidget {
  const _SignalBars({
    required this.level,
    this.heights = const [5, 7, 9, 11, 13],
  });

  final int level;
  final List<double> heights;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final clamped = level.clamp(0, 4);
    final color = clamped < 2
        ? c.labDown
        : clamped > 2
        ? c.labTint
        : c.labSignalMid;
    final glow = c.dark && clamped != 2;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: 2.5,
      children: [
        for (var i = 0; i < heights.length; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 3,
            height: heights[i],
            decoration: BoxDecoration(
              color: color.withValues(alpha: i <= clamped ? .94 : .17),
              borderRadius: BorderRadius.circular(1.5),
              boxShadow: glow && i <= clamped
                  ? [
                      BoxShadow(
                        color: color.withValues(alpha: .42),
                        blurRadius: 6,
                      ),
                    ]
                  : null,
            ),
          ),
      ],
    );
  }
}

@immutable
class _LabMenuItem {
  const _LabMenuItem({
    required this.label,
    required this.onTap,
    this.subtitle,
    this.trailing,
    this.leading,
    this.glyph,
    this.checked = false,
    this.divider = false,
    this.enabled = true,
    this.hintNote,
    this.key,
  });

  final String label;
  final VoidCallback onTap;
  final String? subtitle;
  final String? trailing;
  final Widget? leading;
  final String? glyph;
  final bool checked;
  final bool divider;
  final bool enabled;
  final String? hintNote;
  final Key? key;
}

/// Blue-toned anchored popover menu tailored to Style Lab surfaces.
class _LabAnchoredMenu extends StatefulWidget {
  const _LabAnchoredMenu({
    required this.items,
    required this.trigger,
    this.title,
    this.subtitle,
    this.right = false,
    this.above = false,
    this.besideRight = false,
    this.panelKey,
    this.matchTriggerWidth = false,
    this.compact = false,
    this.width,
    this.minWidth = 224,
    this.menuKey,
  });

  final List<_LabMenuItem> items;
  final Widget Function(VoidCallback open, bool isOpen) trigger;
  final String? title;
  final String? subtitle;
  final bool right;
  final bool above;
  final bool besideRight;
  final GlobalKey? panelKey;
  final bool matchTriggerWidth;
  final bool compact;
  final double? width;
  final double minWidth;
  final Key? menuKey;

  @override
  State<_LabAnchoredMenu> createState() => _LabAnchoredMenuState();
}

class _LabAnchoredMenuState extends State<_LabAnchoredMenu> {
  UiPopoverAnchor? _anchor;
  double _width = 224;
  final _menuFocus = FocusNode();

  @override
  void dispose() {
    _menuFocus.dispose();
    super.dispose();
  }

  void _close() {
    _menuFocus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    if (mounted) setState(() => _anchor = null);
  }

  void _open() {
    if (_anchor != null) {
      _close();
      return;
    }
    // Own keyboard focus so Enter while a menu is open never triggers generate.
    _menuFocus.requestFocus();
    final box = context.findRenderObject()! as RenderBox;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final desiredWidth =
        widget.width ??
        (widget.matchTriggerWidth
            ? math.max(widget.minWidth, box.size.width)
            : widget.minWidth);
    _width = math.min(desiredWidth, math.max(160.0, screenWidth - 24));

    if (widget.besideRight) {
      final topLeft = box.localToGlobal(Offset.zero);
      final bottomRight = box.localToGlobal(box.size.bottomRight(Offset.zero));
      double sideRight = bottomRight.dx;
      final panelRender = widget.panelKey?.currentContext?.findRenderObject();
      if (panelRender is RenderBox && panelRender.hasSize) {
        sideRight = panelRender
            .localToGlobal(panelRender.size.topRight(Offset.zero))
            .dx;
      }
      final rightX = sideRight + 12;
      if (rightX + _width <= screenWidth - 12) {
        setState(
          () => _anchor = UiPopoverAnchor(
            Offset(rightX, math.max(12.0, topLeft.dy - 44)),
          ),
        );
      } else {
        setState(
          () => _anchor = UiPopoverAnchor(
            Offset(bottomRight.dx, bottomRight.dy + 6),
            alignRight: true,
          ),
        );
      }
      return;
    }

    final corner = widget.right
        ? box.size.bottomRight(Offset.zero)
        : box.size.bottomLeft(Offset.zero);
    setState(
      () => _anchor = UiPopoverAnchor(
        box.localToGlobal(
          widget.above ? Offset(corner.dx, -8) : corner + const Offset(0, 6),
        ),
        alignBottom: widget.above,
        alignRight: widget.right,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final radius = widget.compact ? 13.0 : 17.0;
    final itemRadius = widget.compact ? 8.0 : 10.0;
    return UiPopover(
      anchor: _anchor,
      onDismiss: _close,
      builder: (_) => Focus(
        focusNode: _menuFocus,
        child: Container(
          key: widget.menuKey,
          width: _width,
          padding: EdgeInsets.all(widget.compact ? 5 : 6),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: c.labMenu,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: c.labEdge),
            boxShadow: [
              BoxShadow(
                color:
                    (c.dark ? const Color(0xff030814) : const Color(0xff12294d))
                        .withValues(alpha: c.dark ? .44 : .14),
                blurRadius: 48,
                offset: const Offset(0, 20),
              ),
              BoxShadow(
                color:
                    (c.dark ? const Color(0xff040a18) : const Color(0xff12294d))
                        .withValues(alpha: c.dark ? .30 : .08),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.title != null)
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          10,
                          widget.subtitle == null ? 7 : 9,
                          10,
                          widget.subtitle == null ? 6 : 3,
                        ),
                        child: Text(
                          widget.title!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(
                            widget.subtitle == null ? 11.5 : 13,
                            color: widget.subtitle == null
                                ? c.labSoft
                                : c.labText,
                            weight: widget.subtitle == null
                                ? FontWeight.w600
                                : FontWeight.w700,
                          ),
                        ),
                      ),
                    if (widget.subtitle != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 1, 10, 9),
                        child: Text(
                          widget.subtitle!,
                          style: UiText.sans(12, color: c.labSub, height: 1.45),
                        ),
                      ),
                    for (final item in widget.items) ...[
                      if (item.divider)
                        Container(
                          height: 1,
                          margin: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          color: c.labLine,
                        ),
                      Opacity(
                        opacity: item.enabled ? 1 : .44,
                        child: UiPressable(
                          key: item.key,
                          onTap: item.enabled
                              ? () {
                                  _close();
                                  item.onTap();
                                }
                              : null,
                          builder: (context, over) {
                            final fg = item.checked ? c.labTint : c.labInk;
                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 110),
                              constraints: BoxConstraints(
                                minHeight: item.subtitle != null
                                    ? 48
                                    : widget.compact
                                    ? 34
                                    : 39,
                              ),
                              padding: EdgeInsets.symmetric(
                                horizontal: widget.compact ? 10 : 11,
                                vertical: item.subtitle != null ? 6 : 7,
                              ),
                              decoration: BoxDecoration(
                                color: item.checked
                                    ? c.labPick
                                    : over
                                    ? c.labHover
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(itemRadius),
                              ),
                              child: Row(
                                spacing: 10,
                                children: [
                                  if (item.leading != null)
                                    item.leading!
                                  else if (item.glyph != null)
                                    UiGlyph(
                                      item.glyph!,
                                      size: 16,
                                      color: item.checked
                                          ? c.labTint
                                          : c.labSub,
                                    ),
                                  Expanded(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      spacing: 1,
                                      children: [
                                        Text(
                                          item.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: UiText.sans(
                                            13,
                                            color: fg,
                                            weight: item.checked
                                                ? FontWeight.w600
                                                : FontWeight.w500,
                                          ),
                                        ),
                                        if (item.subtitle != null)
                                          Text(
                                            item.subtitle!,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: UiText.sans(
                                              11,
                                              color: c.labSoft,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (item.trailing != null)
                                    Text(
                                      item.trailing!,
                                      style: UiText.sans(
                                        11,
                                        color: item.checked
                                            ? c.labTint.withValues(alpha: .82)
                                            : c.labSoft,
                                        weight: FontWeight.w500,
                                      ),
                                    ),
                                  if (item.checked)
                                    UiGlyph(
                                      UiGlyphs.check,
                                      size: 15,
                                      strokeWidth: 2.2,
                                      color: c.labTint,
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      if (item.hintNote != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 3, 10, 7),
                          child: Text(
                            item.hintNote!,
                            style: UiText.sans(
                              11.5,
                              color: c.labSoft,
                              height: 1.45,
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      child: widget.trigger(_open, _anchor != null),
    );
  }
}

/// Style-lab themed numeric readout box matching `labField` instead of neutral gray.
class _LabNumBox extends StatefulWidget {
  const _LabNumBox({
    required this.value,
    required this.onSubmitted,
    required this.min,
    required this.max,
    required this.decimals,
  });

  final double value;
  final ValueChanged<double>? onSubmitted;
  final double min;
  final double max;
  final int decimals;

  @override
  State<_LabNumBox> createState() => _LabNumBoxState();
}

class _LabNumBoxState extends State<_LabNumBox> {
  late final TextEditingController _ctrl = TextEditingController(text: _fmt());
  final _focus = FocusNode();

  String _fmt() => widget.value.toStringAsFixed(widget.decimals);

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(covariant _LabNumBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && oldWidget.value != widget.value) {
      _ctrl.text = _fmt();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    final parsed = double.tryParse(_ctrl.text.trim());
    if (parsed == null || widget.onSubmitted == null) {
      _ctrl.text = _fmt();
      return;
    }
    final clamped = parsed.clamp(widget.min, widget.max).toDouble();
    final rounded = double.parse(clamped.toStringAsFixed(widget.decimals));
    _ctrl.text = rounded.toStringAsFixed(widget.decimals);
    if (rounded != widget.value) widget.onSubmitted!(rounded);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return SizedBox(
      height: 31,
      child: TextField(
        controller: _ctrl,
        focusNode: _focus,
        enabled: widget.onSubmitted != null,
        textAlign: TextAlign.center,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onSubmitted: (_) => _commit(),
        style: UiText.mono(
          12.5,
          color: widget.onSubmitted == null ? c.labSoft : c.labInk,
          weight: FontWeight.w500,
        ),
        cursorColor: c.labTint,
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: c.labField,
          hoverColor: Colors.transparent,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 7,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: c.labLine),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: c.labTint),
          ),
          disabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: c.labLine),
          ),
        ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  _DashedRRectPainter({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    ).deflate(0.7);
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        final end = math.min(d + 6.0, metric.length);
        canvas.drawPath(metric.extractPath(d, end), paint);
        d += 10.5;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter old) =>
      old.color != color || old.radius != radius;
}

class _Atmosphere extends StatelessWidget {
  const _Atmosphere({required this.image});
  final StyleImage? image;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (image != null)
            Opacity(
              opacity: c.dark ? 0.53 : .23,
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: 82,
                  sigmaY: 82,
                  tileMode: TileMode.clamp,
                ),
                child: Image(
                  image: _backdrop(image!),
                  fit: BoxFit.cover,
                  errorBuilder: (_, e, s) => const SizedBox(),
                ),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  c.labBg.withValues(alpha: .92),
                  c.labBg.withValues(alpha: .16),
                  c.labBg.withValues(alpha: .60),
                ],
                stops: const [0, .61, 1],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  c.labBg.withValues(alpha: .70),
                  c.labBg.withValues(alpha: 0),
                  c.labBg.withValues(alpha: 0),
                  c.labBg.withValues(alpha: .88),
                ],
                stops: const [0, .28, .55, 1],
              ),
            ),
          ),
          CustomPaint(painter: _Dots(c.labSub)),
        ],
      ),
    );
  }
}

class _Dots extends CustomPainter {
  _Dots(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.7;
    for (var y = 9.0; y < size.height; y += 18) {
      paint.color = color.withValues(
        alpha: .21 * (1 - (y / size.height - .43).abs() * 2).clamp(0.0, 1.0),
      );
      canvas.drawPoints(ui.PointMode.points, [
        for (var x = 9.0; x < size.width; x += 18) Offset(x, y),
      ], paint);
    }
  }

  @override
  bool shouldRepaint(_Dots old) => color != old.color;
}

/// Applies an eased vertical alpha fade at the top/bottom edges without
/// changing widget-tree structure (preserving child scroll & page animations
/// and avoiding offscreen layers when both fades are inactive).
class _VerticalEdgeFade extends SingleChildRenderObjectWidget {
  const _VerticalEdgeFade({
    super.key,
    required this.topFade,
    required this.bottomFade,
    required this.fadeExtent,
    this.maxStop = 0.28,
    super.child,
  });

  final double topFade;
  final double bottomFade;
  final double fadeExtent;
  final double maxStop;

  @override
  _RenderVerticalEdgeFade createRenderObject(BuildContext context) =>
      _RenderVerticalEdgeFade(
        topFade: topFade,
        bottomFade: bottomFade,
        fadeExtent: fadeExtent,
        maxStop: maxStop,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderVerticalEdgeFade renderObject,
  ) {
    renderObject
      ..topFade = topFade
      ..bottomFade = bottomFade
      ..fadeExtent = fadeExtent
      ..maxStop = maxStop;
  }
}

class _RenderVerticalEdgeFade extends RenderProxyBox {
  _RenderVerticalEdgeFade({
    required double topFade,
    required double bottomFade,
    required double fadeExtent,
    required double maxStop,
  }) : _topFade = topFade,
       _bottomFade = bottomFade,
       _fadeExtent = fadeExtent,
       _maxStop = maxStop;

  double _topFade;
  double _bottomFade;
  double _fadeExtent;
  double _maxStop;

  bool get _active => _topFade > 0.01 || _bottomFade > 0.01;

  set topFade(double value) {
    if (_topFade == value) return;
    final wasActive = _active;
    _topFade = value;
    if (wasActive != _active) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  set bottomFade(double value) {
    if (_bottomFade == value) return;
    final wasActive = _active;
    _bottomFade = value;
    if (wasActive != _active) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  set fadeExtent(double value) {
    if (_fadeExtent == value) return;
    _fadeExtent = value;
    if (_active) markNeedsPaint();
  }

  set maxStop(double value) {
    if (_maxStop == value) return;
    _maxStop = value;
    if (_active) markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null && _active;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    if (!_active || size.height <= 0) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    final h = size.height;
    final band = math.min(_fadeExtent, h * 0.24);
    final stop = (band / h).clamp(0.0, _maxStop);
    Color alpha(double a) => Color.fromRGBO(255, 255, 255, a.clamp(0.0, 1.0));
    double ease(double t, double fade) => 1.0 - fade * (1.0 - t);
    final shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        alpha(ease(0.0, _topFade)),
        alpha(ease(0.45, _topFade)),
        alpha(ease(0.85, _topFade)),
        Colors.white,
        Colors.white,
        alpha(ease(0.85, _bottomFade)),
        alpha(ease(0.45, _bottomFade)),
        alpha(ease(0.0, _bottomFade)),
      ],
      stops: [
        0.0,
        stop * 0.35,
        stop * 0.72,
        stop,
        1.0 - stop,
        1.0 - stop * 0.72,
        1.0 - stop * 0.35,
        1.0,
      ],
    ).createShader(Offset.zero & size);
    layer ??= ShaderMaskLayer();
    (layer! as ShaderMaskLayer)
      ..shader = shader
      ..maskRect = offset & size
      ..blendMode = BlendMode.dstIn;
    context.pushLayer(layer!, super.paint, offset);
  }
}
