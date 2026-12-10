import 'package:nai_launcher/core/utils/primary_activator.dart';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/enums/quality_tag_preset.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_new_badge.dart';
import '../kit/ui_block_pill.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_extra_icons.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_inputs.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_lib_nav.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_slider.dart';
import '../kit/ui_text.dart';
import 'blocks_contract.dart';
import 'blocks_gallery.dart';
import 'blocks_format.dart';
import 'blocks_parts.dart';

/// 图标网格（原型 `.icg`）：每格 30、圆角 7、间距 4，一行 10 个；第一格是默认图标，后面是原 40 个。
/// 选中：块色 14% 底 + 1.5px 块色内描边 + 块色图标。
/// C03：第 42 格「更多」展开新增图标；NSFW 一组默认不显示，展开后再点末格才出现。
class BlockIconGrid extends StatefulWidget {
  const BlockIconGrid({
    super.key,
    required this.selected,
    required this.color,
    required this.onChanged,
    this.iconKeys = UiBlockIcon.legacyKeys,
  });

  /// 前排（默认原 40 格）；其余图标按「新增 → NSFW」依次接在后面，同一个网格。
  final List<String> iconKeys;
  final String? selected;
  final Color color;

  /// null = 默认图标。
  final ValueChanged<String?> onChanged;

  static const cell = 30.0, gap = 4.0, columns = 10;

  /// 可见约 4.5 行：第 5 行故意只露一半，提示下面还能滚（10-27 用户确认）。
  static const viewport = cell * 4.5 + gap * 4;

  @override
  State<BlockIconGrid> createState() => _BlockIconGridState();
}

class _BlockIconGridState extends State<BlockIconGrid> {
  final _scroll = ScrollController();

  List<String?> get _all {
    final front = widget.iconKeys;
    final rest = [
      for (final k in UiBlockIcon.keys)
        if (!front.contains(k)) k,
    ];
    return [
      null,
      ...front,
      for (final k in rest)
        if (!UiExtraIcons.nsfw.contains(k)) k,
      for (final k in rest)
        if (UiExtraIcons.nsfw.contains(k)) k,
    ];
  }

  @override
  void initState() {
    super.initState();
    // 选中项在视区外（新增 / NSFW 图标）时，打开就滚到它那一行。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final i = _all.indexOf(widget.selected);
      if (i < 0) return;
      const step = BlockIconGrid.cell + BlockIconGrid.gap;
      final top = (i ~/ BlockIconGrid.columns) * step;
      final pos = _scroll.position;
      if (top + BlockIconGrid.cell > pos.viewportDimension) {
        _scroll.jumpTo(
          (top - step).clamp(pos.minScrollExtent, pos.maxScrollExtent),
        );
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final color = widget.color;
    Widget cell(String? key) {
      final on = key == widget.selected;
      return UiPressable(
        key: Key('block-icon-${key ?? 'default'}'),
        onTap: () => widget.onChanged(key),
        builder: (context, hover) => Container(
          width: BlockIconGrid.cell,
          height: BlockIconGrid.cell,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? color.withValues(alpha: .14) : (hover ? c.hover : null),
            borderRadius: BorderRadius.circular(7),
            border: on ? Border.all(color: color, width: 1.5) : null,
          ),
          child: UiBlockIcon(key, size: 15, color: on ? color : c.muted),
        ),
      );
    }

    const width =
        BlockIconGrid.cell * BlockIconGrid.columns +
        BlockIconGrid.gap * (BlockIconGrid.columns - 1);
    return SizedBox(
      key: const Key('block-icon-scroll'),
      width: width,
      height: BlockIconGrid.viewport,
      // 网格内部滚轮；露半行提示可滚，不额外画滚动条（会压住最右一列）。
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: SingleChildScrollView(
          controller: _scroll,
          physics: const ClampingScrollPhysics(),
          child: Wrap(
            spacing: BlockIconGrid.gap,
            runSpacing: BlockIconGrid.gap,
            children: [for (final k in _all) cell(k)],
          ),
        ),
      ),
    );
  }
}

/// 编辑块 / 新建块（原型 `editModal`）：1000 × 744（窗口小时缩到 92%）、圆角 16。
/// 左 330 预览（预览图可拖动 / 滚轮缩放、正文里的样子、卡片样子、来源）；右边 名称 + 文件夹 · 内容（正面 / 负面 / 纯文本）·
/// 外观（10 色 + 可滚图标网格 + 6 种外观直接画效果）· 标签 · 附带参数。Ctrl+Enter 保存，Esc 取消。
class BlockEditDialog extends StatefulWidget {
  const BlockEditDialog({super.key, required this.data, required this.actions});

  final BlockEditData data;
  final BlockEditActions actions;

  @override
  State<BlockEditDialog> createState() => _BlockEditDialogState();
}

enum _Tab { positive, negative, text }

class _BlockEditDialogState extends State<BlockEditDialog> {
  late BlockDraft _d = widget.data.draft;
  int _thumbIndex = 0;
  bool _hoveringThumbnailDrop = false;
  bool _showRange = true;
  bool _detailRange = false;
  late var _tab = widget.data.draft.atoms == null ? _Tab.text : _Tab.positive;
  late final _text = TextEditingController(
    text:
        widget.data.draft.text ??
        (widget.data.draft.atoms ?? const []).join(', '),
  );
  final _positiveEditor = GlobalKey<_AtomEditorState>();
  final _negativeEditor = GlobalKey<_AtomEditorState>();
  var _confirmDelete = false;
  late var _replaceSelection = widget.data.replaceSelection ?? false;
  UiPopoverAnchor? _pop;
  WidgetBuilder? _popBuilder;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _set(BlockDraft d) => setState(() => _d = d);

  List<String> get _atoms => _d.atoms ?? BlocksFormat.split(_text.text);

  _AtomEditorState? get _activeEditor => switch (_tab) {
    _Tab.positive => _positiveEditor.currentState,
    _Tab.negative => _negativeEditor.currentState,
    _Tab.text => null,
  };

  bool get _valid =>
      _atoms.isNotEmpty ||
      _d.negativeAtoms.isNotEmpty ||
      _activeEditor?.hasPendingInput == true;

  void _save() {
    _activeEditor?.commitPending();
    if (!_valid) return;
    final d = _tab == _Tab.text
        ? _d.copyWith(plain: true, text: _text.text)
        : _d.copyWith(title: _d.title.trim());
    widget.actions.onSave(d.copyWith(title: d.title.trim()));
  }

  void _open(BuildContext ctx, WidgetBuilder builder, {bool above = false}) {
    final box = ctx.findRenderObject()! as RenderBox;
    setState(() {
      _pop = UiPopoverAnchor(
        box.localToGlobal(
          above
              ? box.size.topLeft(const Offset(0, -6))
              : box.size.bottomLeft(const Offset(0, 6)),
        ),
        alignBottom: above,
      );
      _popBuilder = builder;
    });
  }

  void _closePop() => setState(() => _pop = null);

  void _setThumbnailDropHover(bool hovering) {
    if (_hoveringThumbnailDrop != hovering) {
      setState(() => _hoveringThumbnailDrop = hovering);
    }
  }

  BoxDecoration? _thumbnailDropHighlight(BuildContext context, double radius) {
    if (!_hoveringThumbnailDrop) return null;
    final accent = context.ui.accent;
    return BoxDecoration(
      color: accent.withValues(alpha: .12),
      border: Border.all(color: accent, width: 2),
      borderRadius: BorderRadius.circular(radius),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final mq = MediaQuery.sizeOf(context);
    final w = math.min(1000.0, mq.width * .92);
    final h = math.min(744.0, mq.height * .92);
    final narrow = w < 820;
    final isNew = widget.data.blockId == null;

    final editor = CallbackShortcuts(
      bindings: {
        const PrimaryActivator(LogicalKeyboardKey.enter): _save,
        const PrimaryActivator(LogicalKeyboardKey.numpadEnter): _save,
      },
      child: UiPopover(
        anchor: _pop,
        onDismiss: _closePop,
        builder: (ctx) => _popBuilder?.call(ctx) ?? const SizedBox.shrink(),
        child: Container(
          key: const Key('block-edit'),
          width: w,
          height: h,
          foregroundDecoration: narrow
              ? _thumbnailDropHighlight(context, 16)
              : null,
          child: UiPopoverSurface(
            radius: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 56,
                  padding: const EdgeInsets.only(left: 22, right: 10),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.line)),
                  ),
                  child: Row(
                    spacing: 10,
                    children: [
                      Text(
                        widget.data.titleOverride ??
                            (isNew
                                ? l10n.blocks_newBlock
                                : l10n.blocks_editBlockTitle),
                        style: UiText.sans(
                          16,
                          weight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          isNew
                              ? l10n.blocks_newBlockHint
                              : l10n.blocks_editHint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(12, color: c.faint),
                        ),
                      ),
                      if (narrow &&
                          widget.actions.wrapThumbnailDrop != null &&
                          _d.thumbs.isNotEmpty)
                        _compactPreview(),
                      UiIconBox(
                        key: const Key('block-edit-close'),
                        glyph: UiGlyphs.close,
                        glyphSize: 17,
                        tooltip: l10n.blocks_close,
                        onTap: widget.actions.onCancel,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!narrow) _preview(context),
                      Expanded(child: _form(context)),
                    ],
                  ),
                ),
                Container(
                  height: 60,
                  padding: const EdgeInsets.only(left: 22, right: 18),
                  decoration: BoxDecoration(
                    color: c.panel,
                    border: Border(top: BorderSide(color: c.line)),
                  ),
                  child: Row(
                    spacing: 8,
                    children: [
                      if (widget.actions.onDelete != null && !_confirmDelete)
                        UiBtn(
                          key: const Key('block-edit-delete'),
                          tone: UiBtnTone.ghost,
                          color: c.error,
                          onTap: () => setState(() => _confirmDelete = true),
                          children: [
                            const UiGlyph(UiGlyphs.trash, size: 14),
                            Text(l10n.blocks_deleteBlock),
                          ],
                        ),
                      if (_confirmDelete) ...[
                        Text(
                          l10n.blocks_deleteConfirmInline,
                          style: UiText.sans(
                            12.5,
                            weight: FontWeight.w600,
                            color: c.error,
                          ),
                        ),
                        UiBtn(
                          key: const Key('block-edit-delete-no'),
                          size: UiBtnSize.small,
                          onTap: () => setState(() => _confirmDelete = false),
                          children: [Text(l10n.blocks_cancel)],
                        ),
                        UiBtn(
                          key: const Key('block-edit-delete-yes'),
                          size: UiBtnSize.small,
                          color: c.error,
                          onTap: widget.actions.onDelete,
                          children: [Text(l10n.blocks_delete)],
                        ),
                      ],
                      if (widget.data.replaceSelection != null &&
                          widget.actions.onDelete == null)
                        UiPressable(
                          key: const Key('block-edit-replace-selection'),
                          onTap: () {
                            final next = !_replaceSelection;
                            setState(() => _replaceSelection = next);
                            widget.actions.onReplaceSelectionChanged?.call(
                              next,
                            );
                          },
                          builder: (context, hover) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: hover ? c.hover : c.control,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _replaceSelection
                                    ? c.accent.withValues(alpha: .35)
                                    : c.line,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 8,
                              children: [
                                UiSwitch(value: _replaceSelection),
                                Text(
                                  l10n.blocks_replaceSelection,
                                  style: UiText.sans(12, color: c.ink),
                                ),
                              ],
                            ),
                          ),
                        ),
                      const Spacer(),
                      UiGlyph(UiGlyphs.keyboard, size: 13, color: c.faint),
                      Text(
                        l10n.blocks_saveShortcut,
                        style: UiText.sans(12, color: c.faint),
                      ),
                      const SizedBox(width: 4),
                      UiBtn(
                        key: const Key('block-edit-cancel'),
                        size: UiBtnSize.large,
                        onTap: widget.actions.onCancel,
                        children: [Text(l10n.blocks_cancel)],
                      ),
                      UiBtn(
                        key: const Key('block-edit-save'),
                        size: UiBtnSize.large,
                        tone: UiBtnTone.primary,
                        onTap: _valid ? _save : null,
                        children: [Text(l10n.blocks_save)],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return widget.actions.wrapThumbnailDrop?.call(
          child: editor,
          onHover: _setThumbnailDropHover,
          onDrop: _appendThumbs,
        ) ??
        editor;
  }

  Widget _compactPreview() {
    final thumbs = _d.thumbs;
    final label = context.l10n.blocks_previewCount(thumbs.length);
    return Tooltip(
      message: label,
      child: Image(
        image: thumbs[_thumbIndex].image,
        width: 28,
        height: 28,
        fit: BoxFit.cover,
      ),
    );
  }

  /// 编辑中的块（给预览用）。
  BlockData get _shown => BlockData(
    id: widget.data.blockId ?? 'draft',
    title: _d.title.trim().isEmpty
        ? (_atoms.isEmpty ? context.l10n.blocks_untitled : _atoms.first)
        : _d.title.trim(),
    color: _d.color,
    icon: _d.icon,
    look: _d.look,
    atoms: _atoms,
    negativeAtoms: _d.negativeAtoms,
    thumb: _d.thumb,
    additionalThumbs: _d.additionalThumbs,
    folderName: widget.data.folders
        .where((f) => f.id == _d.folderId)
        .firstOrNull
        ?.name,
    createdAt: DateTime(2000),
    updatedAt: DateTime(2000),
  );

  Widget _preview(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final b = _shown;
    final data = widget.data;
    final thumbs = _d.thumbs;
    final t = thumbs.elementAtOrNull(_thumbIndex);
    final target = _detailRange
        ? l10n.blocks_rangeDetail
        : l10n.blocks_rangeHover;
    void select(int index) => setState(() => _thumbIndex = index);
    void update(BlockThumb value) {
      final changed = [..._d.thumbs];
      changed[_thumbIndex] = value;
      _setThumbs(changed);
    }

    void move(int delta) =>
        select((_thumbIndex + delta + thumbs.length) % thumbs.length);
    return Container(
      key: const Key('block-edit-preview-panel'),
      width: 330,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(right: BorderSide(color: c.line)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            BlockLabel(
              l10n.blocks_preview,
              count: thumbs.isEmpty
                  ? null
                  : '${_thumbIndex + 1} / ${thumbs.length}',
              trailing: Semantics(
                toggled: _showRange,
                button: true,
                child: UiPressable(
                  key: const Key('block-edit-show-range'),
                  onTap: () => setState(() => _showRange = !_showRange),
                  builder: (context, _) => Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Icon(Icons.crop_free, size: 13, color: c.faint),
                      Text(
                        l10n.blocks_showRange,
                        style: UiText.sans(10, color: c.muted),
                      ),
                      UiSwitch(value: _showRange, width: 22, height: 12),
                    ],
                  ),
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BlockSeg<bool>(
                  values: const [false, true],
                  selected: _detailRange,
                  mini: true,
                  expand: true,
                  keyOf: (v) =>
                      Key('block-edit-range-${v ? 'detail' : 'hover'}'),
                  labelOf: (v) =>
                      v ? l10n.blocks_rangeDetail : l10n.blocks_rangeHover,
                  onTap: (v) => setState(() => _detailRange = v),
                ),
                const SizedBox(height: 12),
                Container(
                  key: const Key('block-edit-preview-image'),
                  height: 210,
                  foregroundDecoration: _thumbnailDropHighlight(context, 10),
                  child: t == null
                      ? UiDashedBox(
                          radius: 10,
                          color: c.strong,
                          child: Center(
                            child: UiBtn(
                              key: const Key('block-edit-pick'),
                              size: UiBtnSize.small,
                              onTap: _pick,
                              children: [
                                const UiGlyph(UiGlyphs.picture, size: 13),
                                Text(l10n.blocks_addThumb),
                              ],
                            ),
                          ),
                        )
                      : _Crop(
                          key: ObjectKey(t.image),
                          thumb: t,
                          showRange: _showRange,
                          target: _detailRange
                              ? blockInspectorPreviewSize
                              : blockHoverPreviewSize,
                          onChanged: update,
                          onPick: () => _pick(replace: true),
                          onClear: () {
                            final remaining = [..._d.thumbs]
                              ..removeAt(_thumbIndex);
                            _thumbIndex = math.max(
                              0,
                              math.min(_thumbIndex, remaining.length - 1),
                            );
                            _setThumbs(remaining);
                          },
                          onPrevious: thumbs.length > 1 ? () => move(-1) : null,
                          onNext: thumbs.length > 1 ? () => move(1) : null,
                        ),
                ),
                const SizedBox(height: 10),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Text(
                        t != null && _showRange
                            ? l10n.blocks_cropRange(target)
                            : '',
                        key: const Key('block-edit-range-caption'),
                        maxLines: 2,
                        style: UiText.sans(10, color: c.faint, height: 1.5),
                      ),
                    ),
                    if (t != null)
                      Tooltip(
                        message: l10n.blocks_resetZoom,
                        child: UiPressable(
                          key: const Key('block-edit-reset-zoom'),
                          onTap: () => update(t.copyWith(scale: 1)),
                          builder: (context, hover) => Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 4,
                            children: [
                              Icon(
                                Icons.zoom_in,
                                size: 14,
                                color: hover ? c.ink : c.muted,
                              ),
                              Text(
                                '${(t.scale * 100).round()}%',
                                key: const Key('block-edit-zoom-percent'),
                                style: UiText.sans(
                                  10,
                                  color: hover ? c.ink : c.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                if (thumbs.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  BlockThumbnailStrip(
                    images: thumbs,
                    selected: _thumbIndex,
                    onSelected: select,
                    onAdd: _pick,
                    onReorder: _reorderThumbs,
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Text(
                        l10n.blocks_previewCount(thumbs.length),
                        style: UiText.sans(10, color: c.faint),
                      ),
                      const Spacer(),
                      if (thumbs.length > 4)
                        Text(
                          l10n.blocks_scrollPreviews,
                          style: UiText.sans(10, color: c.faint),
                        ),
                    ],
                  ),
                ],
              ],
            ),
            BlockBox(
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: '…, wide shot, '),
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: BlockPill(b),
                    ),
                    const TextSpan(text: ' white dress, blue flower, …'),
                  ],
                ),
                style: UiText.sans(13, color: c.ink, height: 1.6),
              ),
            ),
            BlockBox(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    child: Row(
                      spacing: 6,
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: BlockPill(b, large: true),
                          ),
                        ),
                        if (b.folderName != null)
                          Text(
                            b.folderName!,
                            style: UiText.sans(11, color: c.faint),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                    child: BlockAtoms(
                      b.atoms.isEmpty ? b.negativeAtoms : b.atoms,
                      max: 5,
                    ),
                  ),
                ],
              ),
            ),
            if (data.sourcePath != null)
              Text(
                [
                  l10n.blocks_sourceFile(data.sourcePath!),
                  [
                    if (data.importedAt != null)
                      l10n.blocks_importedAt(
                        BlocksFormat.date(data.importedAt!),
                      ),
                    switch (data.sourceState) {
                      BlockSourceState.synced => l10n.blocks_sourceSynced,
                      BlockSourceState.changed => l10n.blocks_sourceChanged,
                      BlockSourceState.missing => l10n.blocks_sourceMissing,
                      BlockSourceState.none => '',
                    },
                  ].where((s) => s.isNotEmpty).join(' · '),
                ].join('\n'),
                style: UiText.sans(11, color: c.faint, height: 1.7),
              ),
          ],
        ),
      ),
    );
  }

  void _setThumbs(List<BlockThumb> images) => _set(
    _d.copyWith(
      thumb: images.firstOrNull,
      additionalThumbs: images.skip(1).toList(),
      clearThumb: images.isEmpty,
    ),
  );

  void _appendThumbs(List<BlockThumb> added) {
    final images = _d.thumbs;
    _thumbIndex = images.length;
    _setThumbs([...images, ...added]);
  }

  void _reorderThumbs(int from, int to) {
    final images = _d.thumbs;
    final selected = images[_thumbIndex];
    images.insert(to, images.removeAt(from));
    _thumbIndex = images.indexOf(selected);
    _setThumbs(images);
  }

  Future<void> _pick({bool replace = false}) async {
    final List<BlockThumbPick> picked;
    if (!replace && widget.actions.onPickThumbnails != null) {
      picked = await widget.actions.onPickThumbnails!();
    } else {
      final image = await widget.actions.onPickThumbnail();
      picked = [if (image != null) image];
    }
    if (!mounted || picked.isEmpty) return;
    final added = [
      for (final image in picked)
        BlockThumb(image.image, pickToken: image.token),
    ];
    final images = _d.thumbs;
    if (replace && _thumbIndex < images.length) {
      images[_thumbIndex] = added.first;
      _setThumbs(images);
    } else {
      _appendThumbs(added);
    }
  }

  Widget _field(String label, Widget child, {Widget? trailing, String? hint}) {
    final c = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          spacing: 6,
          children: [
            Text(
              label,
              style: UiText.sans(12, weight: FontWeight.w600, color: c.muted),
            ),
            if (hint != null)
              Text(hint, style: UiText.mono(11, color: c.faint)),
            if (trailing != null) ...[const Spacer(), trailing],
          ],
        ),
        child,
      ],
    );
  }

  Widget _form(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final data = widget.data;
    final folder = data.folders.where((f) => f.id == _d.folderId).firstOrNull;
    final p = _d.params;

    final content = switch (_tab) {
      _Tab.positive => KeyedSubtree(
        key: const Key('block-edit-atoms'),
        child: _AtomEditor(
          key: _positiveEditor,
          atoms: _d.atoms ?? const [],
          onChanged: (v) => _set(_d.copyWith(atoms: v)),
          onPendingChanged: () => setState(() {}),
        ),
      ),
      _Tab.negative => KeyedSubtree(
        key: const Key('block-edit-negative'),
        child: _AtomEditor(
          key: _negativeEditor,
          atoms: _d.negativeAtoms,
          onChanged: (v) => _set(_d.copyWith(negativeAtoms: v)),
          onPendingChanged: () => setState(() {}),
        ),
      ),
      _Tab.text => Container(
        height: 150,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: c.strong),
        ),
        child: TextField(
          key: const Key('block-edit-text'),
          controller: _text,
          maxLines: null,
          expands: true,
          style: UiText.mono(12, color: c.ink, height: 1.6),
          cursorColor: c.accent,
          decoration: uiBareDecoration(
            hintText: l10n.blocks_plainTextHint,
            hintStyle: UiText.sans(12, color: c.faint),
          ),
          onChanged: (_) => setState(() {}),
        ),
      ),
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 12,
            children: [
              Expanded(
                child: _field(
                  l10n.blocks_name,
                  UiTextInput(
                    key: const Key('block-edit-title'),
                    value: _d.title,
                    autofocus: widget.data.blockId == null,
                    selectAll: widget.data.replaceSelection != null,
                    hint: _atoms.isEmpty
                        ? l10n.blocks_namePlaceholder
                        : _atoms.first,
                    onChanged: (v) => _set(_d.copyWith(title: v)),
                  ),
                ),
              ),
              SizedBox(
                width: 200,
                child: _field(
                  l10n.blocks_folder,
                  Builder(
                    builder: (ctx) => UiPressable(
                      key: const Key('block-edit-folder'),
                      onTap: () => _open(
                        ctx,
                        (_) => UiMenu(
                          width: 220,
                          onClose: _closePop,
                          items: [
                            UiMenuItem(
                              glyph: UiGlyphs.minus,
                              label: l10n.blocks_uncategorized,
                              checked: _d.folderId == null,
                              onTap: () => _set(_d.copyWith(root: true)),
                            ),
                            for (final f in data.folders)
                              UiMenuItem(
                                glyph: UiGlyphs.folder,
                                label: f.name,
                                indent: f.depth * 16.0,
                                checked: f.id == _d.folderId,
                                onTap: () => _set(_d.copyWith(folderId: f.id)),
                              ),
                          ],
                        ),
                      ),
                      builder: (context, hover) => Container(
                        height: 34,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: hover ? c.hover : c.bg,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: c.strong),
                        ),
                        child: Row(
                          spacing: 8,
                          children: [
                            UiGlyph(UiGlyphs.folder, size: 14, color: c.muted),
                            Expanded(
                              child: Text(
                                folder?.name ?? l10n.blocks_uncategorized,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.sans(13, color: c.ink),
                              ),
                            ),
                            UiGlyph(
                              UiGlyphs.chevronDown,
                              size: 14,
                              color: c.muted,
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
          _field(
            l10n.blocks_content,
            hint: l10n.blocks_items(
              _tab == _Tab.negative ? _d.negativeAtoms.length : _atoms.length,
            ),
            trailing: BlockSeg<_Tab>(
              mini: true,
              values: _Tab.values,
              selected: _tab,
              keyOf: (t) => Key('block-edit-tab-${t.name}'),
              labelOf: (t) => switch (t) {
                _Tab.positive => l10n.blocks_positiveN(_atoms.length),
                _Tab.negative => l10n.blocks_negativeN(_d.negativeAtoms.length),
                _Tab.text => l10n.blocks_plainText,
              },
              onTap: (t) {
                if (t == _tab) return;
                _activeEditor?.commitPending();
                if (t == _Tab.text) {
                  _text.text = (_d.atoms ?? const []).join(', ');
                  _set(_d.copyWith(plain: true));
                } else if (_tab == _Tab.text) {
                  _set(_d.copyWith(atoms: BlocksFormat.split(_text.text)));
                }
                setState(() => _tab = t);
              },
            ),
            content,
          ),
          _field(
            l10n.blocks_appearance,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: BlockColorDots(
                        key: const Key('block-edit-colors'),
                        selected: _d.color,
                        size: 20,
                        onChanged: (col) => _set(_d.copyWith(color: col)),
                      ),
                    ),
                    BlockIconGrid(
                      key: const Key('block-edit-icons'),
                      selected: _d.icon,
                      color: _d.color,
                      onChanged: (k) => _set(
                        k == null
                            ? _d.copyWith(clearIcon: true)
                            : _d.copyWith(icon: k),
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final cw = (box.maxWidth - 12) / 3;
                      return Wrap(
                        key: const Key('block-edit-looks'),
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final look in BlockAppearance.values)
                            UiPressable(
                              key: Key('block-edit-look-${look.name}'),
                              onTap: () => _set(_d.copyWith(look: look)),
                              builder: (context, hover) {
                                final on = _d.look == look;
                                return Container(
                                  width: cw,
                                  height: 46,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: on
                                        ? Color.alphaBlend(
                                            c.accent.withValues(alpha: .04),
                                            c.raised,
                                          )
                                        : (hover ? c.hover : null),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: on ? c.accent : c.line,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    spacing: 3,
                                    children: [
                                      BlockPill(_shown, look: look),
                                      // 固定 46 高：长名称（如日文）缩小，不换行撑破。
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          BlocksFormat.look(context, look),
                                          maxLines: 1,
                                          softWrap: false,
                                          style: UiText.sans(
                                            11,
                                            color: on ? c.accent : c.muted,
                                            height: 1.2,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Expanded(
                child: _field(
                  l10n.blocks_tags,
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 34),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final t in _d.tags)
                          BlockTagChip(
                            t,
                            onRemove: () => _set(
                              _d.copyWith(tags: [..._d.tags]..remove(t)),
                            ),
                          ),
                        Builder(
                          builder: (ctx) => UiBtn(
                            key: const Key('block-edit-add-tag'),
                            size: UiBtnSize.small,
                            tone: UiBtnTone.ghost,
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            onTap: () => _open(
                              ctx,
                              above: true,
                              (_) => _TagPicker(
                                tags: [
                                  for (final t in data.tags)
                                    if (!_d.tags.any((x) => x.name == t.name))
                                      t,
                                ],
                                onPick: (t) {
                                  _closePop();
                                  _set(_d.copyWith(tags: [..._d.tags, t]));
                                },
                              ),
                            ),
                            children: [
                              const UiGlyph(UiGlyphs.plus, size: 13),
                              Text(l10n.blocks_add),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 330,
                child: _field(
                  l10n.blocks_params,
                  Builder(
                    builder: (ctx) {
                      void edit() => _open(
                        ctx,
                        above: true,
                        (_) => _ParamsPanel(
                          params: _d.params ?? const BlockParams(),
                          catalog: data.catalog,
                          onCapture: widget.actions.onCaptureParams,
                          onChanged: (v) => _set(
                            v == null
                                ? _d.copyWith(clearParams: true)
                                : _d.copyWith(params: v),
                          ),
                          onClose: _closePop,
                        ),
                      );
                      if (p == null || p.isEmpty) {
                        return Row(
                          children: [
                            Text(
                              l10n.blocks_noParamsShort,
                              style: UiText.sans(12, color: c.faint),
                            ),
                            const SizedBox(width: 6),
                            UiBtn(
                              key: const Key('block-edit-params'),
                              size: UiBtnSize.small,
                              tone: UiBtnTone.ghost,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              onTap: edit,
                              children: [
                                const UiGlyph(UiGlyphs.plus, size: 13),
                                Text(l10n.blocks_add),
                              ],
                            ),
                          ],
                        );
                      }
                      return Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (p.model case final m?)
                            _chip(data.catalog.model(m), edit),
                          if (p.steps case final s?)
                            _chip(l10n.blocks_steps(s), edit),
                          if (p.scale case final g?)
                            _chip(
                              l10n.blocks_guidance(BlocksFormat.num1(g)),
                              edit,
                            ),
                          if (p.sampler case final s?)
                            _chip(
                              BlocksFormat.shortSampler(
                                data.catalog.sampler(s),
                              ),
                              edit,
                            ),
                          UiIconBox(
                            key: const Key('block-edit-params'),
                            glyph: UiGlyphs.pencil,
                            size: 26,
                            glyphSize: 13,
                            tooltip: l10n.blocks_editParams,
                            onTap: edit,
                          ),
                        ],
                      );
                    },
                  ),
                  hint: null,
                  trailing: Text(
                    l10n.blocks_paramsNotAuto,
                    style: UiText.sans(11, color: c.faint),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(String text, VoidCallback onTap) =>
      UiBtn(size: UiBtnSize.small, onTap: onTap, children: [Text(text)]);
}

/// 预览图裁剪：拖动平移、滚轮或触控板捏合缩放（1…3）。
class _Crop extends StatefulWidget {
  const _Crop({
    super.key,
    required this.thumb,
    required this.onChanged,
    required this.onPick,
    required this.onClear,
    required this.showRange,
    required this.target,
    this.onPrevious,
    this.onNext,
  });
  final BlockThumb thumb;
  final ValueChanged<BlockThumb> onChanged;
  final VoidCallback onPick;
  final VoidCallback onClear;
  final bool showRange;
  final Size target;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  State<_Crop> createState() => _CropState();
}

class _CropState extends State<_Crop> {
  double? _pinchStartScale;
  Size? _imageSize;
  ImageProvider? _resolved;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  void _stopImage() {
    if (_listener != null) _stream?.removeListener(_listener!);
    _listener = null;
    _stream = null;
  }

  void _resolveImage() {
    if (_resolved == widget.thumb.image) return;
    _stopImage();
    _resolved = widget.thumb.image;
    _imageSize = null;
    _stream = widget.thumb.image.resolve(
      createLocalImageConfiguration(context),
    );
    _listener = ImageStreamListener((info, _) {
      final size = Size(
        info.image.width.toDouble(),
        info.image.height.toDouble(),
      );
      info.dispose();
      if (!mounted) return;
      _imageSize = size;
      _stopImage();
      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
      } else {
        setState(() {});
      }
    }, onError: (Object _, StackTrace? __) => _stopImage());
    _stream!.addListener(_listener!);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveImage();
  }

  @override
  void dispose() {
    _stopImage();
    super.dispose();
  }

  // Pan and pinch events can arrive before the parent rebuilds.
  BlockThumb? _pending;

  BlockThumb get _current => _pending ?? widget.thumb;

  void _change(BlockThumb thumb) {
    _pending = thumb;
    widget.onChanged(thumb);
  }

  @override
  void didUpdateWidget(covariant _Crop oldWidget) {
    super.didUpdateWidget(oldWidget);
    _pending = null;
    _resolveImage();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final thumb = widget.thumb;
    return LayoutBuilder(
      builder: (context, box) => Listener(
        onPointerPanZoomStart: (_) => _pinchStartScale = _current.scale,
        onPointerPanZoomUpdate: (event) {
          final start = _pinchStartScale;
          if (start == null) return;
          final scale = (start * event.scale).clamp(1.0, 3.0);
          if (scale != _current.scale) _change(_current.copyWith(scale: scale));
        },
        onPointerPanZoomEnd: (_) => _pinchStartScale = null,
        onPointerSignal: (e) {
          if (e is PointerScrollEvent) {
            GestureBinding.instance.pointerSignalResolver.register(
              e,
              (_) => _change(
                _current.copyWith(
                  scale: (_current.scale - e.scrollDelta.dy / 600).clamp(
                    1.0,
                    3.0,
                  ),
                ),
              ),
            );
          }
        },
        child: GestureDetector(
          key: const Key('block-edit-crop'),
          onPanUpdate: (e) {
            final current = _current;
            _change(
              current.copyWith(
                offsetX:
                    (current.offsetX -
                            e.delta.dx / box.maxWidth * 2 / current.scale)
                        .clamp(-1.0, 1.0),
                offsetY:
                    (current.offsetY -
                            e.delta.dy / box.maxHeight * 2 / current.scale)
                        .clamp(-1.0, 1.0),
              ),
            );
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.move,
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
              ),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: c.accent.withValues(alpha: .5),
                  width: 2,
                ),
              ),
              child: BlockGalleryFrame(
                onPrevious: widget.onPrevious,
                onNext: widget.onNext,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_imageSize == null)
                      UiCroppedImage(
                        image: thumb.image,
                        offsetX: thumb.offsetX,
                        offsetY: thumb.offsetY,
                        scale: thumb.scale,
                      )
                    else
                      Positioned.fromRect(
                        rect: blockEditorImageRect(
                          _imageSize!,
                          box.biggest,
                          thumb,
                          target: widget.target,
                        ),
                        child: Image(image: thumb.image, fit: BoxFit.fill),
                      ),
                    if (widget.showRange && _imageSize != null)
                      IgnorePointer(
                        child: CustomPaint(
                          key: const Key('block-edit-crop-range'),
                          painter: BlockPreviewGuidePainter(
                            blockPreviewRange(
                              _imageSize!,
                              box.biggest,
                              widget.target,
                              thumb,
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      left: 8,
                      bottom: 8,
                      child: _darkBtn(
                        UiGlyphs.picture,
                        l10n.blocks_changeImage,
                        widget.onPick,
                        const Key('block-edit-pick'),
                      ),
                    ),
                    Positioned(
                      right: 8,
                      top: 8,
                      child: _darkBtn(
                        UiGlyphs.close,
                        '',
                        widget.onClear,
                        const Key('block-edit-clear-thumb'),
                        tip: l10n.blocks_removePreview,
                      ),
                    ),
                    Positioned(
                      right: 10,
                      bottom: 12,
                      child: Text(
                        l10n.blocks_cropHint,
                        style:
                            UiText.sans(
                              11,
                              color: Colors.white.withValues(alpha: .9),
                            ).copyWith(
                              shadows: const [
                                Shadow(color: Color(0x80000000), blurRadius: 4),
                              ],
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _darkBtn(
    String glyph,
    String label,
    VoidCallback onTap,
    Key key, {
    String? tip,
  }) => UiPressable(
    key: key,
    onTap: onTap,
    builder: (context, hover) {
      final btn = Container(
        height: 26,
        padding: EdgeInsets.symmetric(horizontal: label.isEmpty ? 6 : 9),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: hover ? .72 : .6),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            UiGlyph(glyph, size: 13, color: Colors.white),
            if (label.isNotEmpty)
              Text(
                label,
                style: UiText.sans(
                  12,
                  weight: FontWeight.w500,
                  color: Colors.white,
                  height: 1.2,
                ),
              ),
          ],
        ),
      );
      return tip == null ? btn : Tooltip(message: tip, child: btn);
    },
  );
}

/// 内容编辑（原型 `.aed`）：已有项是小块（Geist Mono 11.5、24 高），末尾一个输入框；
/// Enter 或逗号成为一项，粘贴一段自动拆分；点一项拿回输入框里改，悬停出 ×，空输入框按退格删最后一项。
class _AtomEditor extends StatefulWidget {
  const _AtomEditor({
    super.key,
    required this.atoms,
    required this.onChanged,
    required this.onPendingChanged,
  });
  final List<String> atoms;
  final ValueChanged<List<String>> onChanged;
  final VoidCallback onPendingChanged;

  @override
  State<_AtomEditor> createState() => _AtomEditorState();
}

class _AtomEditorState extends State<_AtomEditor> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  final _selectionFocus = FocusNode(skipTraversal: true);
  int? _editing;
  int? _hover;
  Set<int>? _selected;
  List<String>? _undoAtoms;

  bool get hasPendingInput => _ctrl.text.trim().isNotEmpty;

  void commitPending() {
    if (hasPendingInput) _commit(_ctrl.text);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    _selectionFocus.dispose();
    super.dispose();
  }

  void _changeAtoms(List<String> atoms) {
    _undoAtoms = null;
    widget.onChanged(atoms);
  }

  void _commit(String raw) {
    final parts = BlocksFormat.split(raw);
    final list = [...widget.atoms];
    if (_editing != null) {
      list.removeAt(_editing!);
      list.insertAll(_editing!, parts);
    } else {
      list.addAll(parts);
    }
    _ctrl.clear();
    setState(() => _editing = null);
    _changeAtoms(list);
  }

  void _startSelection() {
    commitPending();
    _ctrl.clear();
    setState(() {
      _editing = null;
      _hover = null;
      _selected = {};
    });
    _selectionFocus.requestFocus();
  }

  void _selectAll() => setState(() {
    _selected = {for (final (i, _) in widget.atoms.indexed) i};
  });

  void _exitSelection() {
    setState(() => _selected = null);
    _focus.requestFocus();
  }

  void _deleteSelected(Set<int> selected) {
    final atoms = widget.atoms;
    _undoAtoms = atoms;
    _exitSelection();
    widget.onChanged([
      for (final (i, atom) in atoms.indexed)
        if (!selected.contains(i)) atom,
    ]);
  }

  Widget _actions(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final selected = _selected;
    final undo = _undoAtoms;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        runSpacing: 4,
        children: [
          if (selected != null) ...[
            UiBtn(
              key: const Key('block-atom-select-all'),
              size: UiBtnSize.small,
              tone: UiBtnTone.ghost,
              onTap: selected.length == widget.atoms.length ? null : _selectAll,
              children: [Text(l10n.common_selectAll)],
            ),
            Semantics(
              liveRegion: true,
              child: Text(
                l10n.blocks_selectedAtomsN(selected.length),
                style: UiText.sans(12, color: c.muted),
              ),
            ),
            UiBtn(
              key: const Key('block-atom-delete-selected'),
              size: UiBtnSize.small,
              onTap: selected.isEmpty ? null : () => _deleteSelected(selected),
              color: c.error,
              children: [Text(l10n.blocks_deleteAtomsN(selected.length))],
            ),
            UiBtn(
              key: const Key('block-atom-exit-selection'),
              size: UiBtnSize.small,
              tone: UiBtnTone.ghost,
              onTap: _exitSelection,
              children: [Text(l10n.blocks_exitAtomSelection)],
            ),
          ] else ...[
            if (widget.atoms.length >= 2)
              UiBtn(
                key: const Key('block-atom-multi-select'),
                size: UiBtnSize.small,
                tone: UiBtnTone.ghost,
                onTap: _startSelection,
                children: [
                  const UiGlyph(UiGlyphs.box, size: 13),
                  Text(l10n.blocks_multiSelect),
                ],
              ),
            if (undo != null)
              UiBtn(
                key: const Key('block-atom-undo-delete'),
                size: UiBtnSize.small,
                tone: UiBtnTone.accent,
                onTap: _editing == null ? () => _changeAtoms(undo) : null,
                children: [
                  const UiGlyph(UiGlyphs.undo, size: 13),
                  Text(l10n.common_undo),
                ],
              ),
          ],
        ],
      ),
    );
  }

  Widget _atom(BuildContext context, int i, String text) {
    final c = context.ui;
    final key = Key('block-atom-$i');
    final selected = _selected;
    final atom = BlockAtom(
      text,
      small: true,
      mono: true,
      fontSize: 11.5,
      height: 24,
      focused: _editing == i,
      checked: selected?.contains(i),
    );
    if (selected != null) {
      return Semantics(
        checked: selected.contains(i),
        child: UiPressable(
          key: key,
          onTap: () => setState(() {
            if (!selected.add(i)) selected.remove(i);
          }),
          builder: (_, _) => atom,
        ),
      );
    }
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = i),
      onExit: (_) => setState(() => _hover = null),
      child: GestureDetector(
        key: key,
        onTap: () {
          setState(() => _editing = i);
          _ctrl.text = text;
          _focus.requestFocus();
        },
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            atom,
            if (_hover == i && _editing != i)
              Positioned(
                right: -5,
                top: -5,
                child: UiPressable(
                  key: Key('block-atom-remove-$i'),
                  onTap: () {
                    setState(() {
                      if (_editing != null && i < _editing!) {
                        _editing = _editing! - 1;
                      }
                      _hover = null;
                    });
                    _changeAtoms([...widget.atoms]..removeAt(i));
                  },
                  builder: (_, h) => Container(
                    width: 15,
                    height: 15,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: h ? c.error : c.muted,
                      shape: BoxShape.circle,
                    ),
                    child: const UiGlyph(
                      UiGlyphs.close,
                      size: 9,
                      strokeWidth: 2.6,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _input(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    return IntrinsicWidth(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 160),
        child: Focus(
          onKeyEvent: (_, e) {
            if (e is KeyDownEvent &&
                e.logicalKey == LogicalKeyboardKey.backspace &&
                _ctrl.text.isEmpty &&
                widget.atoms.isNotEmpty &&
                _editing == null) {
              _changeAtoms([...widget.atoms]..removeLast());
              return KeyEventResult.handled;
            }
            if (e is KeyDownEvent &&
                e.logicalKey == LogicalKeyboardKey.escape &&
                _editing != null) {
              _ctrl.clear();
              setState(() => _editing = null);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: TextField(
            key: const Key('block-atom-input'),
            controller: _ctrl,
            focusNode: _focus,
            style: UiText.mono(11.5, color: c.ink, height: 1.4),
            cursorColor: c.accent,
            cursorHeight: 15,
            decoration: uiBareDecoration(
              hintText: widget.atoms.isEmpty || _editing == null
                  ? l10n.blocks_atomHint
                  : null,
              hintStyle: UiText.sans(12, color: c.faint),
            ),
            onChanged: (v) {
              if (v.contains(',') || v.contains('\n')) {
                _commit(v);
              } else {
                widget.onPendingChanged();
              }
            },
            onSubmitted: (_) {
              commitPending();
              _focus.requestFocus();
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final selecting = _selected != null;
    return CallbackShortcuts(
      bindings: {
        if (selecting) ...{
          const PrimaryActivator(LogicalKeyboardKey.keyA): _selectAll,
          const SingleActivator(LogicalKeyboardKey.escape): _exitSelection,
        },
      },
      child: Focus(
        focusNode: _selectionFocus,
        child: GestureDetector(
          onTap: selecting ? null : _focus.requestFocus,
          child: Container(
            height: 150,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: c.bg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.strong),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SingleChildScrollView(
                      key: const Key('block-atoms-scroll'),
                      child: Wrap(
                        spacing: 5,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final (i, text) in widget.atoms.indexed)
                            _atom(context, i, text),
                          if (!selecting) _input(context),
                        ],
                      ),
                    ),
                  ),
                ),
                if (selecting || widget.atoms.length >= 2 || _undoAtoms != null)
                  _actions(context),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 加标签：已有标签列表 + 新标签（名字 + 8 色）。
class _TagPicker extends StatefulWidget {
  const _TagPicker({required this.tags, required this.onPick});
  final List<BlockTag> tags;
  final ValueChanged<BlockTag> onPick;

  @override
  State<_TagPicker> createState() => _TagPickerState();
}

class _TagPickerState extends State<_TagPicker> {
  var _name = '';
  var _color = const Color(0xFF2563EB);

  static const _palette = [
    Color(0xFF2563EB),
    Color(0xFF16A34A),
    Color(0xFFDC2626),
    Color(0xFF9333EA), //
    Color(0xFFEA580C), Color(0xFF0891B2), Color(0xFFDB2777), Color(0xFF64748B),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    return UiPopoverSurface(
      key: const Key('block-tag-picker'),
      width: 260,
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          if (widget.tags.isNotEmpty) ...[
            BlockLabel(l10n.blocks_existingTags),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final t in widget.tags)
                  BlockTagChip(
                    t,
                    key: Key('block-tag-${t.name}'),
                    onTap: () => widget.onPick(t),
                  ),
              ],
            ),
            Container(height: 1, color: c.line),
          ],
          BlockLabel(l10n.blocks_newTag),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final col in _palette)
                  UiPressable(
                    key: Key(
                      'block-tag-color-${col.toARGB32().toRadixString(16)}',
                    ),
                    onTap: () => setState(() => _color = col),
                    builder: (_, _) => Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: col,
                        shape: BoxShape.circle,
                        boxShadow: col == _color
                            ? [
                                BoxShadow(color: col, spreadRadius: 3.5),
                                BoxShadow(color: c.raised, spreadRadius: 2),
                              ]
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // 名称与添加并排；色板在上方独占一行均分宽度，任何语言／字号都不溢出。
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: UiTextInput(
                  key: const Key('block-tag-name'),
                  value: '',
                  submitOnBlur: false,
                  hint: l10n.blocks_tagName,
                  height: 30,
                  onChanged: (v) => setState(() => _name = v),
                  onSubmitted: (v) {
                    if (v.trim().isNotEmpty) {
                      widget.onPick(BlockTag(v.trim(), _color));
                    }
                  },
                ),
              ),
              UiBtn(
                key: const Key('block-tag-create'),
                size: UiBtnSize.small,
                tone: UiBtnTone.primary,
                onTap: _name.trim().isEmpty
                    ? null
                    : () => widget.onPick(BlockTag(_name.trim(), _color)),
                children: [Text(l10n.blocks_add)],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 附带参数：模型 / 步数 / 引导 / 重缩放 / 采样器 / 噪声；“从当前读取”“清除”。改一项立即写回草稿。
class _ParamsPanel extends StatefulWidget {
  const _ParamsPanel({
    required this.params,
    required this.catalog,
    required this.onCapture,
    required this.onChanged,
    required this.onClose,
  });
  final BlockParams params;
  final BlockParamCatalog catalog;
  final Future<BlockParams?> Function() onCapture;
  final ValueChanged<BlockParams?> onChanged;
  final VoidCallback onClose;

  @override
  State<_ParamsPanel> createState() => _ParamsPanelState();
}

class _ParamsPanelState extends State<_ParamsPanel> {
  static const _custom = '__custom';
  late var _p = widget.params;
  String? _open;
  UiPopoverAnchor? _menuAt;
  List<UiMenuItem> _menuItems = const [];

  void _openMenu(BuildContext anchor, List<UiMenuItem> items) {
    final box = anchor.findRenderObject()! as RenderBox;
    setState(() {
      _menuItems = items;
      _menuAt = UiPopoverAnchor(
        box.localToGlobal(box.size.bottomLeft(const Offset(0, 4))),
      );
    });
  }

  void _set(BlockParams p) {
    setState(() => _p = p);
    widget.onChanged(p);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final cat = widget.catalog;
    Widget row(String label, Widget child) => Row(
      spacing: 10,
      children: [
        SizedBox(
          width: 64,
          child: Text(label, style: UiText.sans(12, color: c.muted)),
        ),
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: child),
        ),
      ],
    );
    Widget pick(
      String key,
      Map<String, String> options,
      String? value,
      ValueChanged<String> onPick,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UiPressable(
          key: Key('block-param-$key'),
          onTap: () => setState(() => _open = _open == key ? null : key),
          builder: (context, hover) => Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: hover ? c.hover : c.control,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    value == null
                        ? l10n.blocks_keepCurrent
                        : (options[value] ?? value),
                    style: UiText.sans(
                      12.5,
                      color: value == null ? c.faint : c.ink,
                    ),
                  ),
                ),
                UiGlyph(
                  _open == key ? UiGlyphs.chevronUp : UiGlyphs.chevronDown,
                  size: 13,
                  color: c.muted,
                ),
              ],
            ),
          ),
        ),
        if (_open == key)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final e in options.entries)
                  UiFilterChip(
                    key: Key('block-param-$key-${e.key}'),
                    label: e.value,
                    selected: e.key == value,
                    onTap: () {
                      setState(() => _open = null);
                      onPick(e.key);
                    },
                  ),
              ],
            ),
          ),
      ],
    );
    final model =
        _p.model ?? cat.currentModel ?? ImageModels.animeDiffusionV5Full;
    final qualityNative = BlocksFormat.qualityOptions(context, model);
    final ucNative = {
      for (final type in UcPresets.getPresetsForModel(model).keys)
        '${UcPresets.toApiValue(type)}': BlocksFormat.ucLabel(context, type),
    };
    final qualityPreview = _p.qualityCustomBlockId != null
        ? cat.customPresetContents[_p.qualityCustomBlockId]
        : QualityTags.getQualityTags(
            model,
            preset:
                QualityTagPreset.tryParse(_p.qualityPreset) ??
                QualityTagPreset.none,
          );
    final ucPreview = _p.ucCustomBlockId != null
        ? cat.customPresetContents[_p.ucCustomBlockId]
        : _p.ucPreset == null
        ? null
        : UcPresets.getPresetContentByInt(model, _p.ucPreset!);
    List<UiMenuItem> blockItems(
      String key,
      String? selected,
      ValueChanged<String> onPick, {
      bool divider = false,
    }) => [
      for (final (i, e) in cat.customPresets.entries.indexed)
        UiMenuItem(
          key: Key('block-param-$key-block-${e.key}'),
          glyph: UiGlyphs.stack,
          label: e.value,
          divider: divider && i == 0,
          checked: selected == e.key,
          onTap: () => onPick(e.key),
        ),
    ];
    // 下拉触发器（原型 `.inp` + chevron）。
    Widget dropdown(
      String key,
      String label,
      String? glyph,
      List<UiMenuItem> Function() items,
    ) => Builder(
      builder: (ctx) => UiPressable(
        key: Key('block-param-$key'),
        onTap: () => _openMenu(ctx, items()),
        builder: (context, hover) => Container(
          height: 28,
          constraints: const BoxConstraints(maxWidth: 170),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: hover ? c.hover : c.control,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              if (glyph != null) UiGlyph(glyph, size: 13, color: c.muted),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(12.5, color: c.ink, height: 1.2),
                ),
              ),
              UiGlyph(UiGlyphs.chevronDown, size: 12, color: c.muted),
            ],
          ),
        ),
      ),
    );
    final panel = UiPopoverSurface(
      key: const Key('block-params-panel'),
      width: 330,
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 9,
        children: [
          Row(
            children: [
              BlockLabel(l10n.blocks_params),
              const Spacer(),
              UiBtn(
                key: const Key('block-param-capture'),
                size: UiBtnSize.small,
                onTap: () async {
                  final p = await widget.onCapture();
                  if (p != null && mounted) _set(p);
                },
                children: [
                  const UiGlyph(UiGlyphs.download, size: 13),
                  Text(l10n.blocks_captureParams),
                ],
              ),
            ],
          ),
          row(
            l10n.blocks_paramModel,
            pick(
              'model',
              cat.models,
              _p.model,
              (v) => _set(_p.copyWith(model: v)),
            ),
          ),
          row(
            l10n.blocks_paramSteps,
            UiNumBox(
              key: const Key('block-param-steps'),
              value: (_p.steps ?? 28).toDouble(),
              decimals: 0,
              min: 1,
              max: 50,
              changed: _p.steps != null,
              onSubmitted: (v) => _set(_p.copyWith(steps: v.round())),
            ),
          ),
          row(
            l10n.blocks_paramGuidance,
            Row(
              spacing: 8,
              children: [
                UiNumBox(
                  key: const Key('block-param-scale'),
                  value: _p.scale ?? 5,
                  decimals: 1,
                  max: 10,
                  changed: _p.scale != null,
                  onSubmitted: (v) => _set(_p.copyWith(scale: v)),
                ),
                Text(
                  l10n.blocks_paramRescale,
                  style: UiText.sans(12, color: c.muted),
                ),
                UiNumBox(
                  key: const Key('block-param-rescale'),
                  value: _p.cfgRescale ?? 0,
                  max: 1,
                  changed: _p.cfgRescale != null,
                  onSubmitted: (v) => _set(_p.copyWith(cfgRescale: v)),
                ),
              ],
            ),
          ),
          row(
            l10n.blocks_paramSampler,
            pick(
              'sampler',
              cat.samplers,
              _p.sampler,
              (v) => _set(_p.copyWith(sampler: v)),
            ),
          ),
          row(
            l10n.blocks_paramNoise,
            pick(
              'noise',
              cat.noiseSchedules,
              _p.noiseSchedule,
              (v) => _set(_p.copyWith(noiseSchedule: v)),
            ),
          ),
          _PresetRow(
            key: const Key('block-param-quality-row'),
            label: l10n.qualityTags_label,
            badge: uiNewBadge(context, 'presets.quality', l10n.gen_menuNew),
            control: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Builder(
                  builder: (segContext) => BlockSeg<String>(
                    key: const Key('block-param-quality'),
                    values: [...qualityNative.keys, _custom],
                    selected: _p.qualityCustomBlockId != null
                        ? _custom
                        : _p.qualityPreset,
                    keyOf: (v) => Key('block-param-quality-$v'),
                    labelOf: (v) => v == _custom
                        ? l10n.blocks_presetCustom
                        : qualityNative[v]!,
                    onTap: (v) => v == _custom
                        ? _openMenu(
                            segContext,
                            blockItems(
                              'quality',
                              _p.qualityCustomBlockId,
                              (id) =>
                                  _set(_p.copyWith(qualityCustomBlockId: id)),
                            ),
                          )
                        : _set(
                            _p.copyWith(
                              qualityPreset: v,
                              clearQualityCustom: true,
                            ),
                          ),
                  ),
                ),
                if (_p.qualityCustomBlockId case final id?)
                  dropdown(
                    'quality-block',
                    cat.customPresets[id] ?? id,
                    UiGlyphs.stack,
                    () => blockItems(
                      'quality',
                      id,
                      (v) => _set(_p.copyWith(qualityCustomBlockId: v)),
                    ),
                  ),
              ],
            ),
            preview: qualityPreview,
          ),
          _PresetRow(
            key: const Key('block-param-uc-row'),
            label: l10n.ucPreset_label,
            badge: uiNewBadge(context, 'presets.uc', l10n.gen_menuNew),
            control: dropdown(
              'uc',
              _p.ucCustomBlockId != null
                  ? cat.customPresets[_p.ucCustomBlockId] ?? _p.ucCustomBlockId!
                  : _p.ucPreset == null
                  ? l10n.blocks_keepCurrent
                  : ucNative[_p.ucPreset.toString()] ?? '${_p.ucPreset}',
              _p.ucCustomBlockId != null ? UiGlyphs.stack : null,
              () => [
                for (final e in ucNative.entries)
                  UiMenuItem(
                    key: Key('block-param-uc-${e.key}'),
                    label: e.value,
                    checked:
                        _p.ucCustomBlockId == null &&
                        _p.ucPreset?.toString() == e.key,
                    onTap: () => _set(
                      _p.copyWith(
                        ucPreset: int.parse(e.key),
                        clearUcCustom: true,
                      ),
                    ),
                  ),
                ...blockItems(
                  'uc',
                  _p.ucCustomBlockId,
                  (id) => _set(_p.copyWith(ucCustomBlockId: id)),
                  divider: true,
                ),
              ],
            ),
            preview: ucPreview,
          ),
          Text(
            l10n.blocks_presetHint,
            style: UiText.sans(11, color: c.faint, height: 1.6),
          ),
          Row(
            children: [
              UiBtn(
                key: const Key('block-param-clear'),
                size: UiBtnSize.small,
                tone: UiBtnTone.ghost,
                color: c.error,
                onTap: () {
                  widget.onChanged(null);
                  widget.onClose();
                },
                children: [Text(l10n.blocks_clearParams)],
              ),
              const Spacer(),
              UiBtn(
                size: UiBtnSize.small,
                tone: UiBtnTone.primary,
                onTap: widget.onClose,
                children: [Text(l10n.blocks_done)],
              ),
            ],
          ),
        ],
      ),
    );
    return UiPopover(
      anchor: _menuAt,
      onDismiss: () => setState(() => _menuAt = null),
      builder: (_) => UiMenu(
        width: 220,
        items: _menuItems,
        onClose: () => setState(() => _menuAt = null),
      ),
      child: panel,
    );
  }
}

/// 质量词 / 负面预设一行（原型 R04）：左侧蓝竖条 + 标签 +「新」，右侧控件；下面是会追加的正文预览。
class _PresetRow extends StatelessWidget {
  const _PresetRow({
    super.key,
    required this.label,
    required this.badge,
    required this.control,
    required this.preview,
  });
  final String label;
  final String? badge;
  final Widget control;
  final String? preview;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 2,
            margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(
              color: c.accent,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
          SizedBox(
            width: 54,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 4,
                runSpacing: 2,
                children: [
                  Text(label, style: UiText.sans(12, color: c.muted)),
                  if (badge != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: c.brand.withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        badge!,
                        style: UiText.sans(
                          9.5,
                          weight: FontWeight.w600,
                          color: c.accent,
                          height: 1,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Align(alignment: Alignment.centerLeft, child: control),
                if (preview != null && preview!.trim().isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: c.panel,
                      border: Border.all(color: c.line),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      preview!,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.mono(11, color: c.muted, height: 1.55),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
