import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import 'text_codex_icons.dart';
import 'text_studio_contract.dart';
import 'text_studio_visual_stage.dart';

/// 设定集 3.0 子标签枚举。
enum CodexSubTab { lore, backdrops, audio, characters }

/// 统一轻量化 `?` 悬浮提示图标（合并作用域说明与 GM 演出标签语法，保持主界面短句克制）。
class CodexHelpTip extends StatelessWidget {
  const CodexHelpTip({
    super.key,
    required this.message,
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Tooltip(
      message: message,
      waitDuration: const Duration(milliseconds: 220),
      preferBelow: true,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      textStyle: UiText.sans(11.5, color: c.ink, height: 1.5),
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.strong),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: c.dark ? 0.45 : 0.14),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: MouseRegion(
        cursor: SystemMouseCursors.help,
        child: Container(
          width: 16,
          height: 16,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: c.control,
            border: Border.all(color: c.strong),
          ),
          child: Text(
            '?',
            style: UiText.sans(10, weight: FontWeight.w700, color: c.muted),
          ),
        ),
      ),
    );
  }
}

/// 故事顶部「继承来源条」（仅第三方 Pi 故事显示）：
/// 一键勾选本故事要挂载的世界与设定包，以及是否显式启用全局「通用素材库」（按故事勾选，默认不串味）。
class CodexStoryInheritanceStrip extends StatelessWidget {
  const CodexStoryInheritanceStrip({
    super.key,
    required this.story,
    required this.lorebookGroups,
    required this.generalAssets,
    required this.effectiveBackdropsCount,
    required this.effectiveAudioCount,
    required this.effectiveCastCount,
    required this.onToggleGroup,
    required this.onToggleGeneralAssets,
  });

  final TextStory story;
  final List<TextLorebookGroup> lorebookGroups;
  final TextGeneralAssetPool generalAssets;
  final int effectiveBackdropsCount;
  final int effectiveAudioCount;
  final int effectiveCastCount;
  final ValueChanged<String>? onToggleGroup;
  final VoidCallback? onToggleGeneralAssets;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      key: const Key('codex-story-inheritance-strip'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(Icons.hub_outlined, size: 14, color: c.muted),
          const SizedBox(width: 7),
          Text(
            '素材继承',
            style: UiText.sans(11.5, weight: FontWeight.w600, color: c.muted),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final g in lorebookGroups)
                  _InheritToggleChip(
                    key: Key('codex-inherit-group-${g.id}'),
                    label: g.name,
                    selected: story.attachedLoreGroupIds.contains(g.id),
                    onTap: onToggleGroup == null
                        ? null
                        : () => onToggleGroup!(g.id),
                  ),
                _InheritToggleChip(
                  key: const Key('codex-inherit-general-assets'),
                  label: generalAssets.totalCount > 0
                      ? '通用素材库 (${generalAssets.totalCount})'
                      : '通用素材库',
                  selected: story.useGeneralAssets,
                  onTap: onToggleGeneralAssets,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '生效 $effectiveBackdropsCount 景 · $effectiveAudioCount 音 · $effectiveCastCount 角',
            style: UiText.mono(10.5, color: c.faint),
          ),
        ],
      ),
    );
  }
}

class _InheritToggleChip extends StatelessWidget {
  const _InheritToggleChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? c.accent.withValues(alpha: .14) : c.control,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? c.accent.withValues(alpha: .42) : c.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            Container(
              width: 5.5,
              height: 5.5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? c.accent : c.faint,
              ),
            ),
            Text(
              label,
              style: UiText.sans(
                11,
                weight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? c.ink : c.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 设定集下划线子标签栏（极简克制，不堆叠多余色块）。
class CodexSubTabBar extends StatelessWidget {
  const CodexSubTabBar({
    super.key,
    required this.tabs,
    required this.activeTab,
    required this.onSelect,
  });

  final List<({CodexSubTab tab, String label, int count})> tabs;
  final CodexSubTab activeTab;
  final ValueChanged<CodexSubTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      key: const Key('codex-subtab-bar'),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        spacing: 4,
        children: [
          for (final item in tabs)
            InkWell(
              key: Key('codex-subtab-${item.tab.name}'),
              onTap: () => onSelect(item.tab),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(6),
              ),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      width: 2,
                      color: activeTab == item.tab ? c.ink : Colors.transparent,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    Text(
                      item.label,
                      style: UiText.sans(
                        12.5,
                        weight: activeTab == item.tab
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: activeTab == item.tab ? c.ink : c.muted,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5.5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: activeTab == item.tab
                            ? c.control
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '${item.count}',
                        style: UiText.mono(
                          10.5,
                          color: activeTab == item.tab ? c.muted : c.faint,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 设定集「场景背景」16:9 画廊视图（支持故事专属 + 继承来源徽章 + 设为开场 + 本故事覆盖 + Lightbox 暗角/模糊试看）。
class CodexBackdropsGalleryView extends StatelessWidget {
  const CodexBackdropsGalleryView({
    super.key,
    required this.scopeLabel,
    required this.storyIdForResolver,
    required this.isStoryScope,
    required this.defaultBackdropId,
    required this.items,
    required this.twoCol,
    required this.imageResolver,
    required this.onImportBackdrop,
    required this.onEditBackdrop,
    required this.onDeleteBackdrop,
    this.onSetDefaultBackdrop,
    this.onOverrideInheritedBackdrop,
  });

  final String scopeLabel;
  final String storyIdForResolver;
  final bool isStoryScope;
  final String? defaultBackdropId;
  final List<
    ({
      TextStageBackdropAsset asset,
      String sourceLabel,
      bool isInherited,
      bool isLocalOverride,
    })
  >
  items;
  final bool twoCol;
  final TextStageImageResolver? imageResolver;
  final VoidCallback? onImportBackdrop;
  final ValueChanged<TextStageBackdropAsset>? onEditBackdrop;
  final ValueChanged<TextStageBackdropAsset>? onDeleteBackdrop;
  final ValueChanged<String>? onSetDefaultBackdrop;
  final ValueChanged<TextStageBackdropAsset>? onOverrideInheritedBackdrop;

  Future<void> _openEditDialog(
    BuildContext context,
    TextStageBackdropAsset asset,
  ) async {
    final reduceAnimations = studioDialogReduceAnimations(context);
    final nameCtrl = TextEditingController(text: asset.name);
    final noteCtrl = TextEditingController(text: asset.note);
    final saved = await showStudioDialog<TextStageBackdropAsset>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        width: 440,
        title: '编辑场景背景 · ${asset.id}',
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            StudioField(
              label: '场景名称',
              child: StudioTextField(
                controller: nameCtrl,
                autofocus: true,
              ),
            ),
            StudioField(
              label: '给 GM 的氛围与切景提示',
              trailing: '可选',
              child: StudioTextField(
                controller: noteCtrl,
                minLines: 2,
                maxLines: 3,
                hint: '如：冷白荧光灯尽头的十三楼电梯厅，适合诡异巡检或初次踏入',
              ),
            ),
          ],
        ),
        actions: [
          StudioDialogBtn(
            label: '取消',
            onPressed: () => Navigator.pop(ctx),
          ),
          StudioDialogBtn(
            label: '保存',
            tone: StudioDialogBtnTone.primary,
            onPressed: () => Navigator.pop(
              ctx,
              asset.copyWith(
                name: nameCtrl.text.trim().isEmpty
                    ? asset.name
                    : nameCtrl.text.trim(),
                note: noteCtrl.text.trim(),
              ),
            ),
          ),
        ],
      ),
    );
    disposeAfterStudioDialog(
      [nameCtrl, noteCtrl],
      reduceAnimations: reduceAnimations,
    );
    if (saved != null) {
      onEditBackdrop?.call(saved);
    }
  }

  void _openLightbox(BuildContext context, TextStageBackdropAsset asset) {
    final provider = imageResolver?.call(storyIdForResolver, asset.fileName);
    showDialog<void>(
      context: context,
      builder: (_) => _BackdropLightboxDialog(asset: asset, image: provider),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Column(
      key: const Key('codex-backdrops-gallery'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Row(
          children: [
            Text(
              '16:9 场景背景',
              style: UiText.sans(13, weight: FontWeight.w600, color: c.ink),
            ),
            const SizedBox(width: 6),
            const CodexHelpTip(
              message:
                  '点击任意缩略图可试看阅读暗角与景深模糊效果；可设为默认开场背景。\nGM 实时切景语法：<bg id="..." transition="fade|black" blur="true|false"/>',
            ),
            const Spacer(),
            if (onImportBackdrop != null)
              UiChipButton(
                key: const Key('codex-import-backdrop-btn'),
                height: 30,
                primary: true,
                onPressed: onImportBackdrop,
                children: const [
                  Icon(Icons.add_photo_alternate_outlined, size: 14),
                  Text('导入场景背景'),
                ],
              ),
          ],
        ),
        if (items.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.border),
            ),
            child: Column(
              spacing: 8,
              children: [
                Icon(Icons.landscape_outlined, size: 28, color: c.faint),
                Text(
                  '$scopeLabel 暂无场景背景',
                  style: UiText.sans(
                    13,
                    weight: FontWeight.w600,
                    color: c.muted,
                  ),
                ),
                Text(
                  '导入 16:9 场景图后，点击图片可预览阅读暗角与景深模糊效果；AI 演出时将按备注自动切景。',
                  textAlign: TextAlign.center,
                  style: UiText.sans(11.5, color: c.faint),
                ),
              ],
            ),
          )
        else
          LayoutBuilder(
            builder: (ctx, box) {
              final cols = twoCol ? 2 : 1;
              const gap = 12.0;
              final cardW = (box.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final item in items)
                    SizedBox(
                      width: cardW,
                      child: _BackdropGalleryCard(
                        asset: item.asset,
                        sourceLabel: item.sourceLabel,
                        isInherited: item.isInherited,
                        isLocalOverride: item.isLocalOverride,
                        isDefault:
                            defaultBackdropId != null &&
                            defaultBackdropId == item.asset.id,
                        image: imageResolver?.call(
                          storyIdForResolver,
                          item.asset.fileName,
                        ),
                        onPreview: () => _openLightbox(context, item.asset),
                        onCopyTag: () {
                          Clipboard.setData(
                            ClipboardData(
                              text:
                                  '<bg id="${item.asset.id}" transition="fade"/>',
                            ),
                          );
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                content: Text(
                                  '已复制 <bg id="${item.asset.id}" transition="fade"/>',
                                ),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                        },
                        onSetDefault: onSetDefaultBackdrop != null
                            ? () => onSetDefaultBackdrop!(item.asset.id)
                            : null,
                        onOverride:
                            isStoryScope &&
                                item.isInherited &&
                                onOverrideInheritedBackdrop != null
                            ? () => onOverrideInheritedBackdrop!(item.asset)
                            : null,
                        onEdit: !item.isInherited && onEditBackdrop != null
                            ? () => _openEditDialog(context, item.asset)
                            : null,
                        onDelete: !item.isInherited && onDeleteBackdrop != null
                            ? () => onDeleteBackdrop!(item.asset)
                            : null,
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}

class _BackdropGalleryCard extends StatelessWidget {
  const _BackdropGalleryCard({
    required this.asset,
    required this.sourceLabel,
    required this.isInherited,
    required this.isLocalOverride,
    required this.isDefault,
    required this.image,
    required this.onPreview,
    required this.onCopyTag,
    this.onSetDefault,
    this.onOverride,
    this.onEdit,
    this.onDelete,
  });

  final TextStageBackdropAsset asset;
  final String sourceLabel;
  final bool isInherited;
  final bool isLocalOverride;
  final bool isDefault;
  final ImageProvider? image;
  final VoidCallback onPreview;
  final VoidCallback onCopyTag;
  final VoidCallback? onSetDefault;
  final VoidCallback? onOverride;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDefault ? c.accent.withValues(alpha: .5) : c.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onPreview,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (image != null)
                    Image(
                      image: image!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _placeholder(c),
                    )
                  else
                    _placeholder(c),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: .18),
                            Colors.transparent,
                            Colors.black.withValues(alpha: .58),
                          ],
                          stops: const [0.0, 0.45, 1.0],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Row(
                      spacing: 5,
                      children: [
                        _OverlayPill(
                          label: sourceLabel,
                          accent: isLocalOverride,
                        ),
                        if (isDefault)
                          const _OverlayPill(label: '默认开场', accent: true),
                      ],
                    ),
                  ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .65),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        'id=${asset.id}',
                        style: UiText.mono(10, color: Colors.white70),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        asset.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          13,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '复制 <bg/> 标签',
                      onPressed: onCopyTag,
                      icon: Icon(
                        Icons.copy_rounded,
                        size: 14,
                        color: c.muted,
                      ),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 26,
                        minHeight: 26,
                      ),
                      padding: EdgeInsets.zero,
                    ),
                    if (onEdit != null)
                      IconButton(
                        tooltip: '编辑名称与备注',
                        onPressed: onEdit,
                        icon: Icon(
                          Icons.edit_outlined,
                          size: 14,
                          color: c.muted,
                        ),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 26,
                          minHeight: 26,
                        ),
                        padding: EdgeInsets.zero,
                      ),
                    if (onDelete != null)
                      IconButton(
                        tooltip: '删除背景',
                        onPressed: onDelete,
                        icon: Icon(
                          Icons.delete_outline_rounded,
                          size: 14,
                          color: c.error,
                        ),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 26,
                          minHeight: 26,
                        ),
                        padding: EdgeInsets.zero,
                      ),
                  ],
                ),
                Text(
                  asset.note.trim().isNotEmpty
                      ? asset.note.trim()
                      : '暂无 GM 场景备注，点击编辑可补充氛围与切换时机。',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    11.5,
                    color: asset.note.trim().isNotEmpty ? c.muted : c.faint,
                    height: 1.45,
                  ),
                ),
                if (onSetDefault != null || onOverride != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (onSetDefault != null)
                          _SmallActionChip(
                            label: isDefault ? '✓ 已设为开场' : '设为开场',
                            active: isDefault,
                            onTap: onSetDefault!,
                          ),
                        if (onOverride != null)
                          _SmallActionChip(
                            label: '本故事替换覆盖',
                            onTap: onOverride!,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _placeholder(UiColors c) => Container(
    color: c.bg,
    alignment: Alignment.center,
    child: Icon(Icons.image_outlined, size: 28, color: c.faint),
  );
}

class _OverlayPill extends StatelessWidget {
  const _OverlayPill({required this.label, this.accent = false});

  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: accent
            ? c.accent.withValues(alpha: .88)
            : Colors.black.withValues(alpha: .65),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: UiText.sans(
          10,
          weight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _BackdropLightboxDialog extends StatefulWidget {
  const _BackdropLightboxDialog({required this.asset, required this.image});

  final TextStageBackdropAsset asset;
  final ImageProvider? image;

  @override
  State<_BackdropLightboxDialog> createState() =>
      _BackdropLightboxDialogState();
}

class _BackdropLightboxDialogState extends State<_BackdropLightboxDialog> {
  double _dim = 0.54;
  bool _blur = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Dialog(
      backgroundColor: c.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.border),
      ),
      child: SizedBox(
        width: 780,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${widget.asset.name}  (id=${widget.asset.id})',
                      style: UiText.sans(
                        13.5,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded, size: 18, color: c.muted),
                  ),
                ],
              ),
            ),
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (widget.image != null)
                      ImageFiltered(
                        imageFilter: ImageFilter.blur(
                          sigmaX: _blur ? 10 : 0,
                          sigmaY: _blur ? 10 : 0,
                        ),
                        child: Image(image: widget.image!, fit: BoxFit.cover),
                      )
                    else
                      Container(color: c.bg),
                    ColoredBox(color: Colors.black.withValues(alpha: _dim)),
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            '雨点敲在十三楼的磨砂玻璃上，冷白灯管发出一声极轻的嗡鸣。你停下脚步，听见走廊尽头传来钥匙转动的声响。',
                            style: UiText.sans(
                              14.5,
                              color: Colors.white.withValues(alpha: .92),
                              height: 1.75,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Row(
                spacing: 14,
                children: [
                  Text(
                    '暗角压暗 ${(_dim * 100).round()}%',
                    style: UiText.mono(11, color: c.muted),
                  ),
                  Expanded(
                    child: Slider(
                      value: _dim,
                      min: 0.15,
                      max: 0.88,
                      onChanged: (v) => setState(() => _dim = v),
                    ),
                  ),
                  _SmallActionChip(
                    label: _blur ? '景深模糊 · 开' : '景深模糊 · 关',
                    active: _blur,
                    onTap: () => setState(() => _blur = !_blur),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 设定集「音乐与音频」页（#4 + #5 + #9）：
/// - 顶部内置统一三轨总线混音条（BGM / AMB / SFX），与故事右侧控制台双向实时同步；
/// - 通用素材库区分「基础声库（默认暴露，含内置 72 轨覆写/替换/增删/增益）」与「自定义配乐与音效（按故事勾选暴露）」；
/// - 全部采用紧凑多列音效网格，点 ▶ 极速试听，点卡片在右侧展开详情与响度归一化检查器。
class CodexAudioLibraryView extends StatefulWidget {
  const CodexAudioLibraryView({
    super.key,
    required this.scopeLabel,
    required this.storyIdForAudition,
    required this.soundscape,
    required this.actions,
    required this.items,
    required this.onImportAudio,
    required this.onEditAudio,
    required this.onDeleteAudio,
    this.isGeneralPool = false,
    this.generalAssets = TextGeneralAssetPool.empty,
    this.groupIdForScope,
  });

  final String scopeLabel;
  final String? storyIdForAudition;
  final TextSoundscapeLiveState soundscape;
  final TextStudioActions actions;
  final List<
    ({
      TextCustomAudioEntry entry,
      String sourceLabel,
      bool isInherited,
    })
  >
  items;
  final ValueChanged<String>? onImportAudio;
  final ValueChanged<TextCustomAudioEntry>? onEditAudio;
  final ValueChanged<TextCustomAudioEntry>? onDeleteAudio;
  final bool isGeneralPool;
  final TextGeneralAssetPool generalAssets;
  final String? groupIdForScope;

  @override
  State<CodexAudioLibraryView> createState() => _CodexAudioLibraryViewState();
}

enum _AudioScopeTab { base, custom }

class _CompactAudioItem {
  const _CompactAudioItem({
    required this.tileKey,
    required this.displayId,
    required this.name,
    required this.kindLabel,
    required this.categoryLabel,
    required this.note,
    required this.gainDb,
    required this.autoNormalize,
    required this.tagSnippet,
    required this.isBuiltin,
    required this.isBaseCustom,
    required this.isReplaced,
    required this.isPlaying,
    required this.fileLabel,
    this.builtinSpec,
    this.builtinOverride,
    this.customEntry,
    this.isInherited = false,
  });

  final String tileKey;
  final String displayId;
  final String name;
  final String kindLabel;
  final String categoryLabel;
  final String note;
  final double gainDb;
  final bool autoNormalize;
  final String tagSnippet;
  final bool isBuiltin;
  final bool isBaseCustom;
  final bool isReplaced;
  final bool isPlaying;
  final String fileLabel;
  final TextSoundAssetSpec? builtinSpec;
  final TextBaseSoundOverride? builtinOverride;
  final TextCustomAudioEntry? customEntry;
  final bool isInherited;
}

class _CodexAudioLibraryViewState extends State<CodexAudioLibraryView> {
  _AudioScopeTab _scopeTab = _AudioScopeTab.base;
  String _categoryFilter = '全部';
  String? _kindFilter;
  String _searchQuery = '';
  String? _selectedTileKey;
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _inspNameCtrl = TextEditingController();
  final TextEditingController _inspNoteCtrl = TextEditingController();
  String? _syncedInspKey;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _inspNameCtrl.dispose();
    _inspNoteCtrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant CodexAudioLibraryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isGeneralPool != widget.isGeneralPool ||
        oldWidget.groupIdForScope != widget.groupIdForScope) {
      _selectedTileKey = null;
      _syncedInspKey = null;
      _categoryFilter = '全部';
      _kindFilter = null;
      _searchQuery = '';
      _searchCtrl.clear();
    }
  }

  List<_CompactAudioItem> _buildBaseSoundItems() {
    final previewId = widget.soundscape.previewingId;
    final overrides = widget.generalAssets.builtinSoundOverrides;
    final out = <_CompactAudioItem>[];

    // 1. 用户自由新增到「基础声库（默认暴露）」的条目放最前便于编辑
    for (final entry in widget.generalAssets.baseAudioEntries) {
      final kind = entry.isBgm
          ? 'BGM'
          : (entry.isSfx ? '音效' : '环境音');
      final tag = entry.isBgm
          ? '<bgm id="${entry.customRef}" vol="0.65" fade="1200"/>'
          : (entry.isSfx
                ? '<sfx id="${entry.customRef}"/>'
                : '<amb id="${entry.customRef}" vol="0.6"/>');
      out.add(
        _CompactAudioItem(
          tileKey: 'base_custom:${entry.id}',
          displayId: entry.customRef,
          name: entry.name,
          kindLabel: kind,
          categoryLabel: '用户基础',
          note: entry.note,
          gainDb: entry.gainDb,
          autoNormalize: entry.autoNormalize,
          tagSnippet: tag,
          isBuiltin: false,
          isBaseCustom: true,
          isReplaced: false,
          isPlaying: previewId == entry.customRef,
          fileLabel: entry.fileName,
          customEntry: entry,
        ),
      );
    }

    // 2. 内置 72 轨基础声库（应用用户改名/标注/替换/增益/移除状态）
    for (final spec in [...kTextBuiltinAmbSounds, ...kTextBuiltinSfxSounds]) {
      final ov = overrides[spec.id];
      if (ov != null && ov.hidden) continue;
      final name = (ov?.customLabelZh?.trim().isNotEmpty ?? false)
          ? ov!.customLabelZh!.trim()
          : spec.labelZh;
      final note = (ov?.customNote?.trim().isNotEmpty ?? false)
          ? ov!.customNote!.trim()
          : spec.labelEn;
      final tag = spec.isAmbience
          ? '<amb id="${spec.id}" vol="0.6"/>'
          : '<sfx id="${spec.id}"/>';
      out.add(
        _CompactAudioItem(
          tileKey: 'builtin:${spec.id}',
          displayId: spec.id,
          name: name,
          kindLabel: spec.isAmbience ? '环境音' : '音效',
          categoryLabel: spec.category.labelZh,
          note: note,
          gainDb: ov?.gainDb ?? 0.0,
          autoNormalize: ov?.autoNormalize ?? true,
          tagSnippet: tag,
          isBuiltin: true,
          isBaseCustom: false,
          isReplaced: ov?.hasReplacedFile ?? false,
          isPlaying: previewId == spec.id,
          fileLabel: (ov?.hasReplacedFile ?? false)
              ? '已替换: ${ov!.customFileName}'
              : '内置 ${spec.assetPath.split('/').last}',
          builtinSpec: spec,
          builtinOverride: ov,
        ),
      );
    }
    return out;
  }

  List<_CompactAudioItem> _buildCustomItems() {
    final previewId = widget.soundscape.previewingId;
    return [
      for (final item in widget.items)
        () {
          final e = item.entry;
          final kind = e.isBgm ? 'BGM' : (e.isSfx ? '音效' : '环境音');
          final tag = e.isBgm
              ? '<bgm id="${e.customRef}" vol="0.65" fade="1200"/>'
              : (e.isSfx
                    ? '<sfx id="${e.customRef}"/>'
                    : '<amb id="${e.customRef}" vol="0.6"/>');
          return _CompactAudioItem(
            tileKey: 'custom:${e.id}',
            displayId: e.customRef,
            name: e.name,
            kindLabel: kind,
            categoryLabel: item.sourceLabel,
            note: e.note,
            gainDb: e.gainDb,
            autoNormalize: e.autoNormalize,
            tagSnippet: tag,
            isBuiltin: false,
            isBaseCustom: false,
            isReplaced: false,
            isPlaying: previewId == e.customRef,
            fileLabel: e.fileName,
            customEntry: e,
            isInherited: item.isInherited,
          );
        }(),
    ];
  }

  void _syncInspectorFields(_CompactAudioItem? item) {
    if (item == null) {
      _syncedInspKey = null;
      return;
    }
    if (_syncedInspKey != item.tileKey) {
      _syncedInspKey = item.tileKey;
      _inspNameCtrl.text = item.name;
      _inspNoteCtrl.text = item.note;
    }
  }

  void _auditionItem(_CompactAudioItem item) {
    if (item.isBuiltin && item.builtinSpec != null) {
      widget.actions.onAuditionBuiltinSound?.call(item.builtinSpec!.id);
    } else if (item.customEntry != null) {
      widget.actions.onAuditionCustomAudio?.call(
        item.customEntry!,
        storyId: widget.storyIdForAudition,
      );
    }
  }

  void _saveInspectorText(_CompactAudioItem item) {
    final newName = _inspNameCtrl.text.trim();
    final newNote = _inspNoteCtrl.text.trim();
    if (item.isBuiltin && item.builtinSpec != null) {
      final spec = item.builtinSpec!;
      widget.actions.onUpdateBuiltinSoundOverride?.call(
        spec.id,
        (cur) => cur.copyWith(
          customLabelZh: newName == spec.labelZh || newName.isEmpty
              ? null
              : newName,
          clearCustomLabelZh: newName == spec.labelZh || newName.isEmpty,
          customNote: newNote == spec.labelEn || newNote.isEmpty
              ? null
              : newNote,
          clearCustomNote: newNote == spec.labelEn || newNote.isEmpty,
        ),
      );
    } else if (item.isBaseCustom && item.customEntry != null) {
      widget.actions.onUpdateBaseAudio?.call(
        item.customEntry!.copyWith(
          name: newName.isEmpty ? item.customEntry!.name : newName,
          note: newNote,
        ),
      );
    } else if (!item.isInherited && item.customEntry != null) {
      widget.onEditAudio?.call(
        item.customEntry!.copyWith(
          name: newName.isEmpty ? item.customEntry!.name : newName,
          note: newNote,
        ),
      );
    }
  }

  void _updateItemGain(_CompactAudioItem item, double db) {
    final snapped = (db * 2).round() / 2.0;
    if (item.isBuiltin && item.builtinSpec != null) {
      widget.actions.onUpdateBuiltinSoundOverride?.call(
        item.builtinSpec!.id,
        (cur) => cur.copyWith(gainDb: snapped),
      );
    } else if (item.isBaseCustom && item.customEntry != null) {
      widget.actions.onUpdateBaseAudio?.call(
        item.customEntry!.copyWith(gainDb: snapped),
      );
    } else if (!item.isInherited && item.customEntry != null) {
      widget.onEditAudio?.call(item.customEntry!.copyWith(gainDb: snapped));
    }
  }

  void _updateItemAutoNormalize(_CompactAudioItem item, bool enabled) {
    if (item.isBuiltin && item.builtinSpec != null) {
      widget.actions.onUpdateBuiltinSoundOverride?.call(
        item.builtinSpec!.id,
        (cur) => cur.copyWith(autoNormalize: enabled),
      );
    } else if (item.isBaseCustom && item.customEntry != null) {
      widget.actions.onUpdateBaseAudio?.call(
        item.customEntry!.copyWith(autoNormalize: enabled),
      );
    } else if (!item.isInherited && item.customEntry != null) {
      widget.onEditAudio?.call(
        item.customEntry!.copyWith(autoNormalize: enabled),
      );
    }
  }

  void _updateItemKind(_CompactAudioItem item, String kindHint) {
    if (item.customEntry == null || item.isInherited) return;
    final next = item.customEntry!.copyWith(kindHint: kindHint);
    if (item.isBaseCustom) {
      widget.actions.onUpdateBaseAudio?.call(next);
    } else {
      widget.onEditAudio?.call(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final soundscape = widget.soundscape;
    final showingBase = widget.isGeneralPool && _scopeTab == _AudioScopeTab.base;
    final baseItems = widget.isGeneralPool
        ? _buildBaseSoundItems()
        : const <_CompactAudioItem>[];
    final customItems = _buildCustomItems();
    final activeSource = showingBase ? baseItems : customItems;

    // 分类胶囊（含「已修改」）
    final categories = <String>['全部'];
    for (final it in activeSource) {
      if (!categories.contains(it.categoryLabel)) {
        categories.add(it.categoryLabel);
      }
    }
    if (showingBase &&
        activeSource.any(
          (it) =>
              it.isReplaced || it.gainDb.abs() >= 0.05 || !it.autoNormalize,
        )) {
      categories.add('已修改');
    }
    if (!categories.contains(_categoryFilter)) {
      _categoryFilter = '全部';
    }

    final q = _searchQuery.trim().toLowerCase();
    final filtered = activeSource.where((it) {
      if (_kindFilter != null) {
        final normKind = switch (it.kindLabel) {
          'BGM' => 'bgm',
          '环境音' || 'AMB' => 'amb',
          _ => 'sfx',
        };
        if (normKind != _kindFilter) return false;
      }
      if (_categoryFilter == '已修改') {
        if (!it.isReplaced && it.gainDb.abs() < 0.05 && it.autoNormalize) {
          return false;
        }
      } else if (_categoryFilter != '全部' &&
          it.categoryLabel != _categoryFilter) {
        return false;
      }
      if (q.isNotEmpty &&
          !it.name.toLowerCase().contains(q) &&
          !it.displayId.toLowerCase().contains(q) &&
          !it.note.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList(growable: false);

    final selectedItem = _selectedTileKey == null
        ? null
        : activeSource.where((it) => it.tileKey == _selectedTileKey).firstOrNull;
    _syncInspectorFields(selectedItem);

    final hiddenBuiltinCount = widget.generalAssets.hiddenBuiltinIds.length;

    return Column(
      key: const Key('codex-audio-library'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        // 统一三轨总线音量混音条（与故事右侧控制台实时双向同步）
        Container(
          key: const Key('codex-unified-audio-mixer'),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Row(
                children: [
                  Icon(
                    soundscape.muted
                        ? Icons.volume_off_rounded
                        : Icons.tune_rounded,
                    size: 14,
                    color: soundscape.muted ? c.faint : c.accent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '全局三轨音量混音',
                    style: UiText.sans(
                      12.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  const Spacer(),
                  if (soundscape.previewingId != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _SmallActionChip(
                        key: const Key('codex-mixer-stop-preview-btn'),
                        label: '停止试听',
                        onTap: () =>
                            widget.actions.onStopSoundscapePreview?.call(),
                      ),
                    ),
                  _SmallActionChip(
                    key: const Key('codex-mixer-mute-btn'),
                    label: soundscape.muted ? '已静音 · 恢复' : '静音',
                    active: soundscape.muted,
                    onTap: () => widget.actions.onSoundscapeSetMuted?.call(
                      !soundscape.muted,
                    ),
                  ),
                ],
              ),
              LayoutBuilder(
                builder: (ctx, box) {
                  final wide = box.maxWidth >= 640;
                  final sliders = [
                    _CodexBusSlider(
                      key: const Key('codex-mixer-bgm-slider'),
                      title: 'BGM',
                      subtitle: '单轨淡入淡出',
                      value: soundscape.bgmVolume,
                      muted: soundscape.muted,
                      onChanged: (v) =>
                          widget.actions.onSoundscapeSetBgmVolume?.call(v),
                    ),
                    _CodexBusSlider(
                      key: const Key('codex-mixer-amb-slider'),
                      title: '环境音',
                      subtitle: '多轨铺底',
                      value: soundscape.ambVolume,
                      muted: soundscape.muted,
                      onChanged: (v) =>
                          widget.actions.onSoundscapeSetAmbVolume?.call(v),
                    ),
                    _CodexBusSlider(
                      key: const Key('codex-mixer-sfx-slider'),
                      title: '音效',
                      subtitle: '单次触发',
                      value: soundscape.sfxVolume,
                      muted: soundscape.muted,
                      onChanged: (v) =>
                          widget.actions.onSoundscapeSetSfxVolume?.call(v),
                    ),
                  ];
                  if (wide) {
                    return Row(
                      spacing: 14,
                      children: [for (final s in sliders) Expanded(child: s)],
                    );
                  }
                  return Column(spacing: 8, children: sliders);
                },
              ),
            ],
          ),
        ),

        // 作用域切换栏（通用素材库：基础声库 vs 自定义配乐与音效；设定包：项目配乐与音效）
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                if (widget.isGeneralPool) ...[
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: c.control,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: c.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _AudioScopePill(
                          key: const Key('codex-audio-tab-base'),
                          label: '基础声库 (${baseItems.length})',
                          selected: showingBase,
                          onTap: () => setState(() {
                            _scopeTab = _AudioScopeTab.base;
                            _categoryFilter = '全部';
                            _kindFilter = null;
                            _selectedTileKey = null;
                          }),
                        ),
                        _AudioScopePill(
                          key: const Key('codex-audio-tab-custom'),
                          label: '自定义配乐与音效 (${customItems.length})',
                          selected: !showingBase,
                          onTap: () => setState(() {
                            _scopeTab = _AudioScopeTab.custom;
                            _categoryFilter = '全部';
                            _kindFilter = null;
                            _selectedTileKey = null;
                          }),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    showingBase ? '默认暴露给所有第三方故事' : '按故事勾选「通用素材库」后暴露',
                    style: UiText.sans(11.5, color: c.muted),
                  ),
                  // 合并为单个 ? 悬浮提示（包含作用域区别 + GM 调用语法）
                  CodexHelpTip(
                    key: const Key('codex-audio-scope-help-tip'),
                    message: showingBase
                        ? '基础声库（默认暴露）：无需在故事中手动勾选，所有第三方故事默认可用。\n支持自由新增、编辑、替换本地音频、单轨增益/响度归一化与移除（内置项随时可还原默认）。\nGM 调用示例：<amb id="rain" vol="0.6"/>  /  <sfx id="knock"/>'
                        : '自定义配乐与音效（按需暴露）：仅在故事会话中勾选「通用素材库」后才暴露给该故事的 GM，避免特定题材配乐串味。\nGM 调用示例：<bgm id="custom:..." vol="0.65" fade="1200"/>  /  <amb id="custom:..."/>',
                  ),
                ] else ...[
                  Text(
                    '项目配乐与音效',
                    style: UiText.sans(
                      13,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  Text(
                    '${customItems.length}',
                    style: UiText.mono(11, color: c.faint),
                  ),
                  const CodexHelpTip(
                    message:
                        '点卡片左侧 ▶ 极速试听，点卡片本体在右侧展开详情微调单轨增益或替换文件。\nGM 调用示例：<bgm id="custom:..." vol="0.65" fade="1200"/>  /  <amb id="custom:..."/>  /  <sfx id="custom:..."/>',
                  ),
                ],
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                if (showingBase && hiddenBuiltinCount > 0)
                  UiChipButton(
                    key: const Key('codex-restore-removed-builtins-btn'),
                    height: 28,
                    onPressed: widget.actions.onRestoreAllRemovedBuiltinSounds,
                    children: [Text('还原已移除 ($hiddenBuiltinCount)')],
                  ),
                if (showingBase && widget.actions.onImportBaseAudio != null)
                  UiChipButton(
                    key: const Key('codex-import-base-audio-btn'),
                    height: 28,
                    primary: true,
                    onPressed: () =>
                        widget.actions.onImportBaseAudio!(kindHint: 'sfx'),
                    children: const [
                      Icon(Icons.add_rounded, size: 14),
                      Text('新增基础音效'),
                    ],
                  )
                else if (!showingBase && widget.onImportAudio != null) ...[
                  UiChipButton(
                    key: const Key('codex-import-bgm-btn'),
                    height: 28,
                    primary: true,
                    onPressed: () => widget.onImportAudio!('bgm'),
                    children: const [
                      Icon(Icons.add_rounded, size: 14),
                      Text('导入 BGM'),
                    ],
                  ),
                  UiChipButton(
                    key: const Key('codex-import-amb-sfx-btn'),
                    height: 28,
                    onPressed: () => widget.onImportAudio!('amb'),
                    children: const [
                      Icon(Icons.add_rounded, size: 14),
                      Text('导入环境音 / 音效'),
                    ],
                  ),
                ],
              ],
            ),
          ],
        ),

        // 筛选行（搜索 + 分类胶囊）
        if (activeSource.length > 4 || showingBase)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 170,
                height: 27,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  style: UiText.sans(11.5, color: c.ink),
                  decoration: InputDecoration(
                    hintText: '搜索名称 / ID…',
                    hintStyle: UiText.sans(11.5, color: c.faint),
                    isDense: true,
                    filled: true,
                    fillColor: c.control,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 6,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: BorderSide(color: c.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: BorderSide(color: c.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: BorderSide(
                        color: c.accent.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                ),
              ),
              for (final cat in categories)
                _SmallActionChip(
                  label: cat,
                  active: _categoryFilter == cat,
                  onTap: () => setState(() => _categoryFilter = cat),
                ),
            ],
          ),

        // 次级提示行：左侧极简操作提示 + 右侧音轨圆点图例（点击可按轨筛选）
        if (activeSource.isNotEmpty || showingBase)
          Row(
            key: const Key('codex-audio-hint-legend-row'),
            spacing: 12,
            children: [
              Expanded(
                child: selectedItem == null
                    ? Text(
                        '点 ▶ 极速试听 · 点卡片展开详情与增益',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(11, color: c.faint),
                      )
                    : const SizedBox.shrink(),
              ),
              Wrap(
                key: const Key('codex-audio-kind-legend'),
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (!showingBase ||
                      activeSource.any((it) => it.kindLabel == 'BGM'))
                    _AudioKindLegendChip(
                      key: const Key('codex-audio-legend-bgm'),
                      label: 'BGM',
                      color: c.accent,
                      active: _kindFilter == 'bgm',
                      dimmed: _kindFilter != null && _kindFilter != 'bgm',
                      onTap: () => setState(
                        () => _kindFilter = _kindFilter == 'bgm' ? null : 'bgm',
                      ),
                    ),
                  _AudioKindLegendChip(
                    key: const Key('codex-audio-legend-amb'),
                    label: '环境音',
                    color: const Color(0xFF47B881),
                    active: _kindFilter == 'amb',
                    dimmed: _kindFilter != null && _kindFilter != 'amb',
                    onTap: () => setState(
                      () => _kindFilter = _kindFilter == 'amb' ? null : 'amb',
                    ),
                  ),
                  _AudioKindLegendChip(
                    key: const Key('codex-audio-legend-sfx'),
                    label: '音效',
                    color: const Color(0xFFE5A00D),
                    active: _kindFilter == 'sfx',
                    dimmed: _kindFilter != null && _kindFilter != 'sfx',
                    onTap: () => setState(
                      () => _kindFilter = _kindFilter == 'sfx' ? null : 'sfx',
                    ),
                  ),
                ],
              ),
            ],
          ),

        // 主体：左侧紧凑多列音效网格 + 右侧点击展开详情检查器（#5）
        LayoutBuilder(
          builder: (ctx, box) {
            final showSideInspector = selectedItem != null && box.maxWidth >= 680;
            final gridArea = filtered.isEmpty
                ? _EmptyAudioHint(
                    text: showingBase
                        ? '没有匹配的基础声库条目'
                        : '${widget.scopeLabel} 暂无音频 · 支持 .mp3 / .ogg / .wav / .flac / .m4a',
                  )
                : LayoutBuilder(
                    builder: (_, gridBox) {
                      const minTileW = 166.0;
                      const gap = 8.0;
                      final cols = ((gridBox.maxWidth + gap) / (minTileW + gap))
                          .floor()
                          .clamp(1, 5);
                      final tileW =
                          (gridBox.maxWidth - gap * (cols - 1)) / cols;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (final item in filtered)
                            SizedBox(
                              width: tileW,
                              child: _CompactAudioTile(
                                key: Key('codex-audio-tile-${item.tileKey}'),
                                item: item,
                                selected: _selectedTileKey == item.tileKey,
                                onPlayToggle: () => _auditionItem(item),
                                onSelect: () => setState(() {
                                  _selectedTileKey =
                                      _selectedTileKey == item.tileKey
                                      ? null
                                      : item.tileKey;
                                  _syncedInspKey = null;
                                }),
                              ),
                            ),
                        ],
                      );
                    },
                  );

            if (selectedItem == null) {
              return gridArea;
            }
            final inspector = _buildAudioInspector(context, selectedItem);
            if (showSideInspector) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  Expanded(child: gridArea),
                  SizedBox(width: 292, child: inspector),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [inspector, gridArea],
            );
          },
        ),
      ],
    );
  }

  Widget _buildAudioInspector(BuildContext context, _CompactAudioItem item) {
    final c = context.ui;
    final canEdit = !item.isInherited;
    final gainSign = item.gainDb > 0 ? '+' : '';
    final canRestoreBuiltin =
        item.isBuiltin &&
        item.builtinOverride != null &&
        item.builtinOverride!.hasAnyCustomization;

    return Container(
      key: const Key('codex-audio-inspector'),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.strong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Row(
                      spacing: 6,
                      children: [
                        Flexible(
                          child: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(
                              13,
                              weight: FontWeight.w700,
                              color: c.ink,
                            ),
                          ),
                        ),
                        if (item.isReplaced)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE5A00D)
                                  .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '已替换',
                              style: UiText.sans(
                                9.5,
                                weight: FontWeight.w600,
                                color: const Color(0xFFF5C76B),
                              ),
                            ),
                          ),
                      ],
                    ),
                    Text(
                      item.displayId,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.mono(10.5, color: c.faint),
                    ),
                  ],
                ),
              ),
              _SmallActionChip(
                label: item.isPlaying ? '■ 停止' : '▶ 试听',
                active: item.isPlaying,
                onTap: () => _auditionItem(item),
              ),
              const SizedBox(width: 4),
              InkWell(
                key: const Key('codex-audio-inspector-close'),
                onTap: () => setState(() => _selectedTileKey = null),
                borderRadius: BorderRadius.circular(5),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(Icons.close_rounded, size: 15, color: c.muted),
                ),
              ),
            ],
          ),
          Divider(height: 1, color: c.border),
          // 名称
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('名称', style: UiText.sans(11, color: c.muted)),
                  Text(
                    item.isBuiltin
                        ? '内置底库'
                        : (item.isBaseCustom ? '基础声库自建' : item.categoryLabel),
                    style: UiText.sans(10.5, color: c.faint),
                  ),
                ],
              ),
              TextField(
                controller: _inspNameCtrl,
                enabled: canEdit,
                style: UiText.sans(12, color: c.ink),
                onSubmitted: (_) => _saveInspectorText(item),
                onTapOutside: (_) => _saveInspectorText(item),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: c.control,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 7,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: BorderSide(color: c.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: BorderSide(color: c.border),
                  ),
                ),
              ),
            ],
          ),
          // 自定义音频类型切换（BGM / 环境音 / 音效）
          if (!item.isBuiltin && canEdit && item.customEntry != null)
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final opt in const [
                  ('bgm', 'BGM'),
                  ('amb', '环境音'),
                  ('sfx', '音效'),
                ])
                  _SmallActionChip(
                    label: opt.$2,
                    active: item.customEntry!.kindHint == opt.$1 ||
                        (opt.$1 == 'amb' &&
                            item.customEntry!.kindHint == 'auto'),
                    onTap: () => _updateItemKind(item, opt.$1),
                  ),
              ],
            ),
          // 单轨无损增益微调 & 自动响度归一化开关（默认开启，先统一响度再叠加动态范围微调）
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Row(
                children: [
                  Text('单轨增益（无损）', style: UiText.sans(11, color: c.muted)),
                  const Spacer(),
                  Text(
                    '$gainSign${item.gainDb.toStringAsFixed(1)} dB',
                    style: UiText.mono(11, color: c.ink),
                  ),
                  if (canEdit && item.gainDb.abs() >= 0.05) ...[
                    const SizedBox(width: 6),
                    InkWell(
                      key: const Key('codex-audio-gain-reset-btn'),
                      onTap: () => _updateItemGain(item, 0.0),
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        child: Text(
                          '归零',
                          style: UiText.sans(
                            10.5,
                            weight: FontWeight.w500,
                            color: c.accent,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.5,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5.5,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 10,
                  ),
                  activeTrackColor: c.accent,
                  inactiveTrackColor: c.border,
                  thumbColor: c.ink,
                ),
                child: Slider(
                  key: const Key('codex-audio-gain-slider'),
                  value: item.gainDb.clamp(-12.0, 6.0),
                  min: -12.0,
                  max: 6.0,
                  divisions: 36,
                  onChanged: canEdit ? (v) => _updateItemGain(item, v) : null,
                ),
              ),
              // 自动响度归一化独立开关行（默认开启，视觉上与下方操作按钮区分）
              InkWell(
                key: const Key('codex-audio-auto-normalize-toggle'),
                onTap: canEdit
                    ? () => _updateItemAutoNormalize(item, !item.autoNormalize)
                    : null,
                borderRadius: BorderRadius.circular(7),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: c.control,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: c.border),
                  ),
                  child: Row(
                    children: [
                      Text(
                        '自动响度归一化',
                        style: UiText.sans(
                          11.5,
                          weight: FontWeight.w500,
                          color: c.ink,
                        ),
                      ),
                      const SizedBox(width: 5),
                      const CodexHelpTip(
                        message:
                            '默认开启：播放与试听前自动将音频对齐至统一基准响度（环境音 -18 dBFS / BGM·音效 -15 dBFS），再叠加你的单轨增益微调；避免不同来源素材忽大忽小或叠轨失衡。',
                      ),
                      const Spacer(),
                      UiSwitch(value: item.autoNormalize),
                    ],
                  ),
                ),
              ),
            ],
          ),
          // GM 演出标注
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text('GM 演出标注', style: UiText.sans(11, color: c.muted)),
              TextField(
                controller: _inspNoteCtrl,
                enabled: canEdit,
                minLines: 2,
                maxLines: 3,
                style: UiText.sans(11.5, color: c.ink),
                onSubmitted: (_) => _saveInspectorText(item),
                onTapOutside: (_) => _saveInspectorText(item),
                decoration: InputDecoration(
                  hintText: '填写使用时机或氛围备注…',
                  hintStyle: UiText.sans(11.5, color: c.faint),
                  isDense: true,
                  filled: true,
                  fillColor: c.control,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 7,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: BorderSide(color: c.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: BorderSide(color: c.border),
                  ),
                ),
              ),
            ],
          ),
          Text(
            '音源：${item.fileLabel}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiText.mono(10, color: c.faint),
          ),
          Divider(height: 1, color: c.border),
          // 底部操作按钮
          Row(
            spacing: 6,
            children: [
              if (canEdit)
                Expanded(
                  child: UiChipButton(
                    key: const Key('codex-audio-replace-btn'),
                    height: 26,
                    onPressed: () {
                      if (item.isBuiltin && item.builtinSpec != null) {
                        widget.actions.onReplaceBuiltinSoundFile?.call(
                          item.builtinSpec!.id,
                        );
                      } else if (item.isBaseCustom &&
                          item.customEntry != null) {
                        widget.actions.onReplaceBaseAudioFile?.call(
                          item.customEntry!.id,
                        );
                      } else if (item.customEntry != null) {
                        widget.actions.onReplaceScopedAudioFile?.call(
                          audioId: item.customEntry!.id,
                          storyId: widget.storyIdForAudition,
                          groupId: widget.groupIdForScope,
                          isGeneral: widget.isGeneralPool,
                        );
                      }
                    },
                    children: const [
                      Expanded(child: Center(child: Text('替换文件'))),
                    ],
                  ),
                ),
              Expanded(
                child: UiChipButton(
                  height: 26,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: item.tagSnippet));
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text('已复制 ${item.tagSnippet}'),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                  },
                  children: const [
                    Expanded(child: Center(child: Text('复制标签'))),
                  ],
                ),
              ),
            ],
          ),
          if (canEdit)
            Row(
              spacing: 6,
              children: [
                if (canRestoreBuiltin)
                  Expanded(
                    child: UiChipButton(
                      key: const Key('codex-audio-restore-builtin-btn'),
                      height: 26,
                      onPressed: () =>
                          widget.actions.onRestoreBuiltinSoundDefault?.call(
                            item.builtinSpec!.id,
                          ),
                      children: const [
                        Expanded(child: Center(child: Text('还原默认'))),
                      ],
                    ),
                  ),
                Expanded(
                  child: UiChipButton(
                    key: const Key('codex-audio-delete-btn'),
                    height: 26,
                    onPressed: () {
                      if (item.isBuiltin && item.builtinSpec != null) {
                        widget.actions.onUpdateBuiltinSoundOverride?.call(
                          item.builtinSpec!.id,
                          (cur) => cur.copyWith(hidden: true),
                        );
                        setState(() => _selectedTileKey = null);
                      } else if (item.isBaseCustom &&
                          item.customEntry != null) {
                        widget.actions.onDeleteBaseAudio?.call(
                          item.customEntry!.id,
                        );
                        setState(() => _selectedTileKey = null);
                      } else if (item.customEntry != null) {
                        widget.onDeleteAudio?.call(item.customEntry!);
                        setState(() => _selectedTileKey = null);
                      }
                    },
                    children: [
                      Expanded(
                        child: Center(
                          child: Text(
                            item.isBuiltin ? '移出基础声库' : '删除此音频',
                            style: TextStyle(color: c.error),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _AudioScopePill extends StatelessWidget {
  const _AudioScopePill({
    super.key,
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? c.raised : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          label,
          style: UiText.sans(
            11.5,
            weight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? c.ink : c.muted,
          ),
        ),
      ),
    );
  }
}

class _CompactAudioTile extends StatelessWidget {
  const _CompactAudioTile({
    super.key,
    required this.item,
    required this.selected,
    required this.onPlayToggle,
    required this.onSelect,
  });

  final _CompactAudioItem item;
  final bool selected;
  final VoidCallback onPlayToggle;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final kindColor = switch (item.kindLabel) {
      'BGM' => c.accent,
      '环境音' || 'AMB' => const Color(0xFF47B881),
      _ => const Color(0xFFE5A00D),
    };
    final gainText = item.gainDb.abs() >= 0.05
        ? '${item.gainDb > 0 ? '+' : ''}${item.gainDb.toStringAsFixed(1)}dB'
        : null;
    return InkWell(
      onTap: onSelect,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 46,
        padding: const EdgeInsets.fromLTRB(7, 0, 9, 0),
        decoration: BoxDecoration(
          color: item.isPlaying
              ? const Color(0xFF30A46C).withValues(alpha: 0.12)
              : (selected ? c.raised : c.card),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: item.isPlaying
                ? const Color(0xFF30A46C).withValues(alpha: 0.45)
                : (selected ? c.accent.withValues(alpha: 0.5) : c.border),
          ),
        ),
        child: Row(
          spacing: 8,
          children: [
            InkWell(
              onTap: onPlayToggle,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: item.isPlaying
                      ? const Color(0xFF30A46C)
                      : c.control,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: item.isPlaying
                        ? const Color(0xFF30A46C)
                        : c.border,
                  ),
                ),
                child: Icon(
                  item.isPlaying
                      ? Icons.stop_rounded
                      : Icons.play_arrow_rounded,
                  size: 16,
                  color: item.isPlaying ? Colors.white : c.ink,
                ),
              ),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 1,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      12,
                      weight: FontWeight.w500,
                      color: c.ink,
                    ),
                  ),
                  Row(
                    spacing: 5,
                    children: [
                      Tooltip(
                        message: item.kindLabel,
                        waitDuration: const Duration(milliseconds: 220),
                        child: Container(
                          key: Key('codex-audio-kind-dot-${item.tileKey}'),
                          width: 5.5,
                          height: 5.5,
                          decoration: BoxDecoration(
                            color: kindColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      Flexible(
                        child: Text(
                          item.categoryLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(10, color: c.faint),
                        ),
                      ),
                      if (gainText != null)
                        Text(
                          gainText,
                          style: UiText.mono(9.5, color: c.muted),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (item.isReplaced)
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFE5A00D),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CodexBusSlider extends StatelessWidget {
  const _CodexBusSlider({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.muted,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final double value;
  final bool muted;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Row(
      children: [
        SizedBox(
          width: 78,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 1,
            children: [
              Text(
                title,
                style: UiText.sans(
                  11.5,
                  weight: FontWeight.w600,
                  color: muted ? c.faint : c.ink,
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(9.5, color: c.faint),
              ),
            ],
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
              activeTrackColor: muted ? c.faint : c.accent,
              inactiveTrackColor: c.border,
              thumbColor: muted ? c.faint : c.ink,
            ),
            child: Slider(
              value: value.clamp(0.0, 1.0),
              min: 0.0,
              max: 1.0,
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 34,
          child: Text(
            '${(value * 100).round()}%',
            textAlign: TextAlign.right,
            style: UiText.mono(10.5, color: muted ? c.faint : c.muted),
          ),
        ),
      ],
    );
  }
}

class _EmptyAudioHint extends StatelessWidget {
  const _EmptyAudioHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Text(text, style: UiText.sans(11.5, color: c.faint)),
    );
  }
}

/// 设定集「关联角色」视图（故事专属展示主角+挂载+设定包带入；完整设定项目支持一键勾选常驻角色）。
class CodexLinkedCharactersView extends StatelessWidget {
  const CodexLinkedCharactersView({
    super.key,
    required this.personas,
    required this.story,
    required this.group,
    required this.lorebookGroups,
    required this.imageResolver,
    required this.onToggleStoryMount,
    required this.onToggleGroupPersona,
    required this.onOpenPersonaLibrary,
  });

  final List<TextPersona> personas;
  final TextStory? story;
  final TextLorebookGroup? group;
  final List<TextLorebookGroup> lorebookGroups;
  final TextStageImageResolver? imageResolver;
  final ValueChanged<String>? onToggleStoryMount;
  final ValueChanged<String>? onToggleGroupPersona;
  final ValueChanged<String?> onOpenPersonaLibrary;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final inheritedByGroup = <String, String>{};
    if (story != null) {
      for (final gid in story!.attachedLoreGroupIds) {
        final g = lorebookGroups.where((e) => e.id == gid).firstOrNull;
        if (g == null) continue;
        for (final pid in g.linkedPersonaIds) {
          inheritedByGroup.putIfAbsent(pid, () => g.name);
        }
      }
    }

    return Column(
      key: const Key('codex-linked-characters'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                group != null
                    ? '勾选加入「${group!.name}」的常驻角色与实体；挂载该设定包的故事会自动带入其立绘与档案'
                    : '管理本故事的主角、手动参演角色以及随世界设定包带入的常驻角色',
                style: UiText.sans(11.5, color: c.muted),
              ),
            ),
            UiChipButton(
              height: 28,
              onPressed: () => onOpenPersonaLibrary(null),
              children: const [
                TextCodexIcon.personas(size: 14.5),
                Text('角色与实体库 →'),
              ],
            ),
          ],
        ),
        if (personas.isEmpty)
          const _EmptyAudioHint(
            text: '全局「角色与实体库」尚未创建角色，请先前往角色与实体库新建角色并配置立绘差分。',
          )
        else
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final p in personas)
                Builder(
                  builder: (_) {
                    final isProtag = story != null && story!.personaId == p.id;
                    final isDirectMount =
                        story != null &&
                        story!.mountedPersonaIds.contains(p.id);
                    final inheritedGroupName = inheritedByGroup[p.id];
                    final isGroupLinked =
                        group != null && group!.linkedPersonaIds.contains(p.id);
                    final isActive =
                        isProtag ||
                        isDirectMount ||
                        inheritedGroupName != null ||
                        isGroupLinked;
                    final avatarRender = p.resolveAvatarRender();
                    final avatarImg = avatarRender.bodyRef != null
                        ? imageResolver?.call('', avatarRender.bodyRef!)
                        : null;
                    final spriteCount =
                        (p.stageEntity?.variants.length ?? 0) +
                        (p.stageEntity?.poses.length ?? 0);
                    return Container(
                      width: 310,
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: c.card,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isActive
                              ? c.accent.withValues(alpha: .42)
                              : c.border,
                        ),
                      ),
                      child: Row(
                        spacing: 10,
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: c.control,
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(color: c.border),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: avatarImg != null
                                ? Image(image: avatarImg, fit: BoxFit.cover)
                                : Center(
                                    child: Text(
                                      p.name.isEmpty ? '?' : p.name.substring(0, 1),
                                      style: UiText.sans(
                                        15,
                                        weight: FontWeight.w600,
                                        color: c.muted,
                                      ),
                                    ),
                                  ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 2,
                              children: [
                                Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.sans(
                                    13,
                                    weight: FontWeight.w600,
                                    color: c.ink,
                                  ),
                                ),
                                Text(
                                  isProtag
                                      ? '当前主角 {{user}}'
                                      : (inheritedGroupName != null
                                            ? '来自世界观 · $inheritedGroupName'
                                            : (p.hasStageAssets
                                                  ? '$spriteCount 张立绘差分'
                                                  : '纯文字设定档案')),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.sans(11, color: c.muted),
                                ),
                              ],
                            ),
                          ),
                          if (group != null && onToggleGroupPersona != null)
                            _SmallActionChip(
                              key: Key('codex-world-persona-toggle-${p.id}'),
                              label: isGroupLinked ? '已常驻' : '+ 绑定',
                              active: isGroupLinked,
                              onTap: () => onToggleGroupPersona!(p.id),
                            )
                          else if (story != null &&
                              !isProtag &&
                              onToggleStoryMount != null)
                            _SmallActionChip(
                              label: isDirectMount ? '已挂载' : '+ 参演',
                              active: isDirectMount,
                              onTap: () => onToggleStoryMount!(p.id),
                            )
                          else
                            _SmallActionChip(
                              label: '查看',
                              onTap: () => onOpenPersonaLibrary(p.id),
                            ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }
}

/// 设定集左侧栏底部的迷你试听状态条（优先显示设定集独立试听通道；故事声场在离开会话后已自动暂停不打扰）。
class CodexMiniAudioBar extends StatelessWidget {
  const CodexMiniAudioBar({
    super.key,
    required this.soundscape,
    required this.allCustomEntries,
    this.builtinOverrides = const {},
    required this.onStopAll,
  });

  final TextSoundscapeLiveState soundscape;
  final List<TextCustomAudioEntry> allCustomEntries;
  final Map<String, TextBaseSoundOverride> builtinOverrides;
  final VoidCallback? onStopAll;

  @override
  Widget build(BuildContext context) {
    final previewId = soundscape.previewingId;
    if (previewId == null || previewId.isEmpty) return const SizedBox.shrink();
    final c = context.ui;
    final title = TextSoundscapeCatalog.labelFor(
      previewId,
      customEntries: allCustomEntries,
      builtinOverrides: builtinOverrides,
    );
    return Container(
      key: const Key('codex-mini-audio-bar'),
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
      decoration: BoxDecoration(
        color: c.card,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: Row(
        spacing: 8,
        children: [
          Icon(
            Icons.graphic_eq_rounded,
            size: 15,
            color: soundscape.muted ? c.faint : const Color(0xFF30A46C),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 1,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    11.5,
                    weight: FontWeight.w600,
                    color: c.ink,
                  ),
                ),
                Text(
                  soundscape.muted ? '已静音 · 正在试听' : '设定集独立试听中',
                  style: UiText.sans(10, color: c.faint),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '停止试听',
            onPressed: onStopAll,
            icon: Icon(Icons.stop_circle_outlined, size: 17, color: c.muted),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            padding: EdgeInsets.zero,
          ),
        ],
      ),
    );
  }
}

class _AudioKindLegendChip extends StatelessWidget {
  const _AudioKindLegendChip({
    super.key,
    required this.label,
    required this.color,
    required this.active,
    required this.dimmed,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool active;
  final bool dimmed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 120),
        opacity: dimmed ? 0.45 : 1.0,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: active ? c.raised : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: active ? c.strong : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              Text(
                label,
                style: UiText.sans(
                  10.5,
                  weight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? c.ink : c.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmallActionChip extends StatelessWidget {
  const _SmallActionChip({
    super.key,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active ? c.ink : c.control,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: active ? c.ink : c.border,
          ),
        ),
        child: Text(
          label,
          style: UiText.sans(
            11,
            weight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? c.bg : c.muted,
          ),
        ),
      ),
    );
  }
}
