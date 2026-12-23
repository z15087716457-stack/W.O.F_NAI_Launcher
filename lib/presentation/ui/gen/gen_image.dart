import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_text.dart';
import 'gen_contract.dart';
import 'gen_format.dart';
import 'gen_page.dart';
import 'gen_parts.dart';
import 'gen_size_arcs.dart';
import 'gen_size_popover.dart';

/// 图像模块（原型 `imageModuleA`）：尺寸一行（分组下拉、方向分段、宽 × 高）+ 单次张数一行。
class GenImageModule extends StatefulWidget {
  const GenImageModule({super.key, this.showCount = true});
  final bool showCount;

  @override
  State<GenImageModule> createState() => _GenImageModuleState();
}

class _GenImageModuleState extends State<GenImageModule> {
  final _portal = OverlayPortalController();
  ArcSize? _preview, _confirmed;
  GenImageData? _image;
  GenSizeArcs? _arcs;
  bool _snap = true;
  bool _editing = false;

  void _close() {
    if (!_portal.isShowing) return;
    _portal.hide();
    setState(() {
      _preview = null;
    });
  }

  void _toggle({bool editing = false}) {
    if (_portal.isShowing) {
      _close();
      return;
    }
    _editing = editing;
    if (!editing) FocusManager.instance.primaryFocus?.unfocus();
    _portal.show();
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = GenScope.of(context, GenAspect.image).data.image;
    if (_image != next) {
      _preview = null;
      if (_image?.pricing != next.pricing || _image?.count != next.count) {
        _arcs = null;
        _confirmed = null;
      } else if (_confirmed case final last?) {
        if (last.width == next.height && last.height == next.width) {
          _confirmed = (width: next.width, height: next.height, cap: last.cap);
        } else if (last.width != next.width || last.height != next.height) {
          _confirmed = null;
        }
      }
      _image = next;
      if (next.pricing == null && _portal.isShowing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _image?.pricing == null) _close();
        });
      }
    }
  }

  void _commit(ArcSize choice) {
    final scope = GenScope.read(context), img = scope.data.image;
    setState(() {
      _preview = null;
      _confirmed = choice;
    });
    if (choice.width != img.width || choice.height != img.height) {
      scope.actions.onSizeChanged(choice.width, choice.height);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n, c = context.ui;
    final img = GenScope.of(context, GenAspect.image).data.image;
    final price = img.pricing;
    final visible = _portal.isShowing && price != null;
    final current = (
      width: img.width,
      height: img.height,
      cap: _confirmed?.width == img.width && _confirmed?.height == img.height
          ? _confirmed?.cap
          : null,
    );
    final display = _preview ?? current;
    final cost = price?.quote(display.width, display.height, img.count);
    final module = GenModule(
      key: const Key('gen-image'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GenModuleHeader(
            children: [
              Text(l.gen_image),
              if (cost != null && cost != 0) ...[
                const Spacer(),
                Text(
                  GenScope.of(
                        context,
                        GenAspect.generate,
                      ).data.generate.officialEstimate
                      ? l.gen_officialEstimate
                      : l.gen_sizeEstimate,
                  style: UiText.sans(11.5, color: c.muted),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(
                    cost < 0 ? '—' : '$cost Anlas',
                    key: const Key('gen-size-estimate'),
                    style: UiText.sans(
                      13,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
              ],
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: _SizeRow(
              width: display.width,
              height: display.height,
              open: visible,
              onToggle: price == null ? null : _toggle,
              onField: price == null || visible
                  ? null
                  : () => _toggle(editing: true),
            ),
          ),
          if (widget.showCount)
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: _CountRow(),
            ),
        ],
      ),
    );
    return TapRegion(
      groupId: this,
      onTapOutside: visible ? (_) => _close() : null,
      child: OverlayPortal.overlayChildLayoutBuilder(
        controller: _portal,
        overlayChildBuilder: (context, info) {
          if (!visible) return const SizedBox.shrink();
          final bounds = MatrixUtils.transformRect(
            info.childPaintTransform,
            Offset.zero & info.childSize,
          );
          final window = info.overlaySize;
          final width = math
              .min(bounds.width, math.min(window.width - 8, window.height - 60))
              .clamp(230.0, 358.0);
          final height = width + 48;
          final below = window.height - bounds.bottom >= height + 11;
          final beside =
              !below &&
              bounds.top < height + 11 &&
              window.width - bounds.right >= width + 11;
          final dx = beside ? bounds.right + 7 : bounds.right - width;
          final dy = below
              ? bounds.bottom + 7
              : beside
              ? bounds.center.dy - height / 2
              : bounds.top - height - 7;
          final arcs = _arcs ??= GenSizeArcs(price, img.count);
          if (arcs.bands.isEmpty) return const SizedBox.shrink();
          return Positioned(
            left: dx.clamp(4.0, math.max(4.0, window.width - width - 4)),
            top: dy.clamp(4.0, math.max(4.0, window.height - height - 4)),
            width: width,
            child: TapRegion(
              groupId: this,
              child: GenSizePopover(
                key: ValueKey(arcs),
                arcs: arcs,
                current: current,
                display: display,
                snap: _snap,
                autofocus: !_editing,
                onSnap: () => setState(() {
                  _snap = !_snap;
                  _confirmed = null;
                }),
                onPreview: (size) => setState(() => _preview = size),
                onCommit: _commit,
                onClose: _close,
              ),
            ),
          );
        },
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, e) {
            if (visible &&
                e is KeyDownEvent &&
                e.logicalKey == LogicalKeyboardKey.escape) {
              _close();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: module,
        ),
      ),
    );
  }
}

class _SizeRow extends StatelessWidget {
  const _SizeRow({
    required this.width,
    required this.height,
    required this.open,
    required this.onToggle,
    required this.onField,
  });
  final int width, height;
  final bool open;
  final VoidCallback? onToggle, onField;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final scope = GenScope.of(context, GenAspect.image);
    final img = scope.data.image;
    final l = context.l10n;
    final o = GenFormat.orientationOf(width, height);
    final match = img.presets
        .where((p) => p.width == width && p.height == height)
        .firstOrNull;
    final group = match?.group ?? GenSizeGroup.custom;
    GenSizePreset? presetOf(GenSizeGroup g, GenOrientation o) => img.presets
        .where((p) => p.group == g && p.orientation == o)
        .firstOrNull;
    void setOrientation(GenOrientation next) {
      final p = presetOf(group, next);
      if (p != null) {
        scope.actions.onSizeChanged(p.width, p.height);
        return;
      }
      final (w, h) = (width, height);
      final long = w > h ? w : h;
      final short = w > h ? h : w;
      switch (next) {
        case GenOrientation.portrait:
          scope.actions.onSizeChanged(short, long);
        case GenOrientation.landscape:
          scope.actions.onSizeChanged(long, short);
        case GenOrientation.square:
          scope.actions.onSizeChanged(short, short);
      }
    }

    return LayoutBuilder(
      builder: (context, box) {
        // 带弧线入口时提前收紧分段，给宽高输入保留四位数字。
        final tight = box.maxWidth < (onToggle == null ? 350 : 374);
        final compact = box.maxWidth < (onToggle == null ? 330 : 350);
        final fieldWidth = onToggle == null
            ? (tight ? 52.0 : 58.0)
            : (compact
                  ? 43.0
                  : tight
                  ? 47.0
                  : 52.0);
        return Row(
          spacing: compact ? 4 : 8,
          children: [
            Builder(
              builder: (ctx) => UiPressable(
                key: const Key('gen-size-group'),
                onTap: () => scope.controller.openMenu(
                  genBelow(ctx, dy: 4),
                  [
                    for (final g in GenSizeGroup.values.where(
                      (g) => g != GenSizeGroup.custom,
                    ))
                      if (presetOf(g, o) ?? presetOf(g, GenOrientation.portrait)
                          case final p?)
                        UiMenuItem(
                          key: Key('gen-size-${g.name}'),
                          label: GenFormat.sizeGroupLabel(context, g),
                          trailing: '${p.width}×${p.height}',
                          checked: g == group,
                          onTap: () =>
                              scope.actions.onSizeChanged(p.width, p.height),
                        ),
                  ],
                  tag: #size,
                  width: 220,
                ),
                builder: (context, hover) => Container(
                  width: tight ? 80 : 96,
                  height: 32,
                  padding: tight && onToggle != null
                      ? const EdgeInsets.only(left: 7, right: 4)
                      : const EdgeInsets.only(left: 10, right: 8),
                  decoration: BoxDecoration(
                    color: hover || scope.controller.popoverTag == #size
                        ? c.hover
                        : c.control,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Row(
                    spacing: tight && onToggle != null ? 3 : 6,
                    children: [
                      Expanded(
                        child: Text(
                          GenFormat.sizeGroupLabel(context, group),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(13, color: c.ink),
                        ),
                      ),
                      UiGlyph(UiGlyphs.chevronDown, size: 14, color: c.muted),
                    ],
                  ),
                ),
              ),
            ),
            GenTrack<GenOrientation>(
              key: const Key('gen-orientation'),
              values: const [
                GenOrientation.landscape,
                GenOrientation.portrait,
                GenOrientation.square,
              ],
              selected: o,
              itemWidth: compact ? 24 : 34,
              keyOf: (v) => Key('gen-orientation-${v.name}'),
              tooltipOf: (v) => GenFormat.orientationLabel(context, v),
              onChanged: setOrientation,
              itemBuilder: (context, v, on) => UiGlyph(
                switch (v) {
                  GenOrientation.landscape => UiGlyphs.landscape,
                  GenOrientation.portrait => UiGlyphs.portrait,
                  GenOrientation.square => UiGlyphs.square,
                },
                size: 15,
                color: on ? c.ink : c.muted,
              ),
            ),
            const Spacer(),
            Container(
              height: 32,
              decoration: onToggle == null
                  ? null
                  : BoxDecoration(
                      color: c.control,
                      borderRadius: BorderRadius.circular(6),
                    ),
              // 保持装饰层常驻，展开时不替换正在输入的 TextField。
              foregroundDecoration: !open
                  ? const BoxDecoration()
                  : BoxDecoration(
                      border: Border.all(color: c.accent.withValues(alpha: .6)),
                      borderRadius: BorderRadius.circular(6),
                    ),
              child: Row(
                spacing: onToggle == null ? 4 : 0,
                children: [
                  _DimField(
                    key: const Key('gen-width'),
                    value: width,
                    width: fieldWidth,
                    tooltip: l.gen_width,
                    onTap: onField,
                    onSubmit: (v) => scope.actions.onSizeChanged(v, img.height),
                  ),
                  Tooltip(
                    message: l.gen_swapSize,
                    child: UiPressable(
                      key: const Key('gen-swap-size'),
                      onTap: () =>
                          scope.actions.onSizeChanged(img.height, img.width),
                      builder: (context, hover) => SizedBox(
                        width: onToggle == null ? null : 16,
                        child: Text(
                          '×',
                          textAlign: TextAlign.center,
                          style: UiText.sans(
                            12,
                            color: hover ? c.ink : c.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                  _DimField(
                    key: const Key('gen-height'),
                    value: height,
                    width: fieldWidth,
                    tooltip: l.gen_height,
                    onTap: onField,
                    onSubmit: (v) => scope.actions.onSizeChanged(img.width, v),
                  ),
                  if (onToggle != null)
                    GenIb(
                      key: const Key('gen-size-arcs'),
                      glyph: open ? UiGlyphs.chevronUp : UiGlyphs.chevronDown,
                      width: 22,
                      glyphSize: 14,
                      tooltip: l.gen_sizeCost,
                      color: open ? c.accent : c.muted,
                      onTap: onToggle,
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 宽 / 高输入框（原型 `.inp`）：32 高、58 宽、圆角 5、控件底、Geist Mono 12.5。
/// 回车 / 失焦提交，按 64 取整（64–4096）。
class _DimField extends StatefulWidget {
  const _DimField({
    super.key,
    required this.value,
    required this.onSubmit,
    required this.width,
    required this.tooltip,
    required this.onTap,
  });
  final int value;
  final ValueChanged<int> onSubmit;
  final double width;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  State<_DimField> createState() => _DimFieldState();
}

class _DimFieldState extends State<_DimField> {
  late final _c = TextEditingController(text: '${widget.value}');
  final _f = FocusNode();

  @override
  void initState() {
    super.initState();
    _f.addListener(() {
      if (!_f.hasFocus) _commit();
      setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant _DimField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && !_f.hasFocus) _c.text = '${widget.value}';
  }

  @override
  void dispose() {
    _c.dispose();
    _f.dispose();
    super.dispose();
  }

  void _commit() {
    final v = int.tryParse(_c.text.trim());
    if (v == null) {
      _c.text = '${widget.value}';
      return;
    }
    final r = ((v / 64).round() * 64).clamp(64, 4096);
    _c.text = '$r';
    if (r != widget.value) widget.onSubmit(r);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Tooltip(
      message: widget.tooltip,
      child: Container(
        width: widget.width,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.control,
          borderRadius: BorderRadius.circular(5),
          border: _f.hasFocus ? Border.all(color: c.accent) : null,
        ),
        child: TextField(
          controller: _c,
          onTap: widget.onTap,
          focusNode: _f,
          textAlign: TextAlign.center,
          style: UiText.mono(12.5, color: c.ink, height: 1.2),
          cursorColor: c.accent,
          cursorHeight: 14,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: uiBareDecoration(),
          onSubmitted: (_) => _f.unfocus(),
        ),
      ),
    );
  }
}

class _CountRow extends StatelessWidget {
  const _CountRow();

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final scope = GenScope.of(context, GenAspect.image);
    final img = scope.data.image;
    final l = context.l10n;
    final maxCount = img.maxCount < 1 ? 1 : img.maxCount;
    final selected = img.count.clamp(1, maxCount);
    return Row(
      spacing: 8,
      children: [
        Tooltip(message: l.gen_countTip, child: GenLabel(l.gen_count)),
        Expanded(
          child: GenTrack<int>(
            key: const Key('gen-count'),
            values: [for (var i = 1; i <= maxCount; i++) i],
            selected: selected,
            expand: true,
            keyOf: (v) => Key('gen-count-$v'),
            onChanged: scope.actions.onCountChanged,
            itemBuilder: (context, v, on) => Text(
              '$v',
              style: UiText.mono(
                13,
                weight: v == selected ? FontWeight.w600 : FontWeight.w400,
                color: on ? c.ink : c.muted,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
