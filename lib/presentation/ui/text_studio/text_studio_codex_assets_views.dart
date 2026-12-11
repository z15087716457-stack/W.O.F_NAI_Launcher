import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_text.dart';
import 'text_studio_contract.dart';
import 'text_studio_visual_stage.dart';

/// 设定集 3.0 子标签枚举。
enum CodexSubTab { lore, backdrops, audio, characters }

/// 故事顶部「继承来源条」（仅第三方 Pi 故事显示）：
/// 一键勾选本故事要挂载的共享世界观组，以及是否显式启用全局「通用素材库」（策略 2A：按故事勾选，默认不串味）。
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
    final c = context.ui;
    final nameCtrl = TextEditingController(text: asset.name);
    final noteCtrl = TextEditingController(text: asset.note);
    final saved = await showDialog<TextStageBackdropAsset>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.raised,
        title: Text(
          '编辑场景背景 · ${asset.id}',
          style: UiText.sans(13.5, weight: FontWeight.w600, color: c.ink),
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              TextField(
                controller: nameCtrl,
                style: UiText.sans(12.5, color: c.ink),
                decoration: InputDecoration(
                  labelText: '场景名称',
                  labelStyle: UiText.sans(11.5, color: c.muted),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
              ),
              TextField(
                controller: noteCtrl,
                minLines: 2,
                maxLines: 3,
                style: UiText.sans(12, color: c.ink),
                decoration: InputDecoration(
                  labelText: '给 GM 的氛围与切景提示',
                  hintText: '如：冷白荧光灯尽头的十三楼电梯厅，适合诡异巡检或初次踏入',
                  labelStyle: UiText.sans(11.5, color: c.muted),
                  hintStyle: UiText.sans(11.5, color: c.faint),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              ctx,
              asset.copyWith(
                name: nameCtrl.text.trim().isEmpty
                    ? asset.name
                    : nameCtrl.text.trim(),
                note: noteCtrl.text.trim(),
              ),
            ),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    noteCtrl.dispose();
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
            Expanded(
              child: Text(
                '16:9 场景背景画廊 · GM 可通过 <bg id="..." transition="fade|black" blur="true|false"/> 实时切换',
                style: UiText.sans(11.5, color: c.muted),
              ),
            ),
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
                            isStoryScope &&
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
                        onSetDefault:
                            isStoryScope && onSetDefaultBackdrop != null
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

/// 设定集「音乐与音频」页：
/// 顶部内置统一三轨总线混音条（BGM / AMB / SFX），与故事右侧 320px 控制台双向实时同步（单一数据源）；
/// 下方分「BGM 背景音乐」与「自定义环境声场与音效」两区管理并支持直接试听。
class CodexAudioLibraryView extends StatelessWidget {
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

  Future<void> _openEditAudioDialog(
    BuildContext context,
    TextCustomAudioEntry entry,
  ) async {
    final c = context.ui;
    final nameCtrl = TextEditingController(text: entry.name);
    final noteCtrl = TextEditingController(text: entry.note);
    var kind = entry.kindHint;
    final saved = await showDialog<TextCustomAudioEntry>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          backgroundColor: c.raised,
          title: Text(
            '编辑音频资产 · ${entry.customRef}',
            style: UiText.sans(13.5, weight: FontWeight.w600, color: c.ink),
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                TextField(
                  controller: nameCtrl,
                  style: UiText.sans(12.5, color: c.ink),
                  decoration: InputDecoration(
                    labelText: '曲目 / 音频名称',
                    labelStyle: UiText.sans(11.5, color: c.muted),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(7),
                    ),
                  ),
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final opt in const [
                      ('bgm', 'BGM 配乐'),
                      ('amb', 'AMB 持续声场'),
                      ('sfx', 'SFX 瞬发音效'),
                      ('auto', '通用 (AMB/SFX)'),
                    ])
                      _SmallActionChip(
                        label: opt.$2,
                        active: kind == opt.$1,
                        onTap: () => setDialog(() => kind = opt.$1),
                      ),
                  ],
                ),
                TextField(
                  controller: noteCtrl,
                  minLines: 2,
                  maxLines: 3,
                  style: UiText.sans(12, color: c.ink),
                  decoration: InputDecoration(
                    labelText: '给 GM 的情绪与时机备注',
                    hintText: '如：压抑低沉的钢琴配乐，适合真相揭晓或深夜独白',
                    labelStyle: UiText.sans(11.5, color: c.muted),
                    hintStyle: UiText.sans(11.5, color: c.faint),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(7),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                ctx,
                entry.copyWith(
                  name: nameCtrl.text.trim().isEmpty
                      ? entry.name
                      : nameCtrl.text.trim(),
                  note: noteCtrl.text.trim(),
                  kindHint: kind,
                ),
              ),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    noteCtrl.dispose();
    if (saved != null) {
      onEditAudio?.call(saved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final bgmItems = items
        .where((i) => i.entry.isBgm)
        .toList(growable: false);
    final ambSfxItems = items
        .where((i) => !i.entry.isBgm)
        .toList(growable: false);
    final activeBgmId = soundscape.activeBgm?.id;
    final activeAmbIds = {for (final l in soundscape.activeLayers) l.id};

    return Column(
      key: const Key('codex-audio-library'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        // 统一三轨总线音量混音条（与故事右侧控制台实时双向同步）
        Container(
          key: const Key('codex-unified-audio-mixer'),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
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
                  const SizedBox(width: 8),
                  Text(
                    '与故事右侧控制台实时同步',
                    style: UiText.sans(11, color: c.faint),
                  ),
                  const Spacer(),
                  if (soundscape.activeBgm != null ||
                      soundscape.activeLayers.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _SmallActionChip(
                        label: '全部淡出',
                        onTap: () => actions.onSoundscapeFadeAll?.call(),
                      ),
                    ),
                  _SmallActionChip(
                    key: const Key('codex-mixer-mute-btn'),
                    label: soundscape.muted ? '已静音 · 恢复' : '静音',
                    active: soundscape.muted,
                    onTap: () =>
                        actions.onSoundscapeSetMuted?.call(!soundscape.muted),
                  ),
                ],
              ),
              LayoutBuilder(
                builder: (ctx, box) {
                  final wide = box.maxWidth >= 660;
                  final sliders = [
                    _CodexBusSlider(
                      key: const Key('codex-mixer-bgm-slider'),
                      title: 'BGM 配乐',
                      subtitle: '单轨互斥淡入淡出',
                      value: soundscape.bgmVolume,
                      muted: soundscape.muted,
                      onChanged: (v) =>
                          actions.onSoundscapeSetBgmVolume?.call(v),
                    ),
                    _CodexBusSlider(
                      key: const Key('codex-mixer-amb-slider'),
                      title: 'AMB 环境',
                      subtitle: '多轨铺底不打断',
                      value: soundscape.ambVolume,
                      muted: soundscape.muted,
                      onChanged: (v) =>
                          actions.onSoundscapeSetAmbVolume?.call(v),
                    ),
                    _CodexBusSlider(
                      key: const Key('codex-mixer-sfx-slider'),
                      title: 'SFX 音效',
                      subtitle: '瞬发事件',
                      value: soundscape.sfxVolume,
                      muted: soundscape.muted,
                      onChanged: (v) =>
                          actions.onSoundscapeSetSfxVolume?.call(v),
                    ),
                  ];
                  if (wide) {
                    return Row(
                      spacing: 14,
                      children: [
                        for (final s in sliders) Expanded(child: s),
                      ],
                    );
                  }
                  return Column(spacing: 8, children: sliders);
                },
              ),
            ],
          ),
        ),

        // 区段 1：BGM 背景音乐
        _AudioSectionHeader(
          title: 'BGM 背景音乐',
          subtitle: 'GM 使用 <bgm id="custom:..." vol="0.65" fade="1200"/> 切歌，绝不打断雨声等环境铺底',
          count: bgmItems.length,
          actionLabel: '导入 BGM',
          actionKey: const Key('codex-import-bgm-btn'),
          onAction: onImportAudio == null ? null : () => onImportAudio!('bgm'),
        ),
        if (bgmItems.isEmpty)
          _EmptyAudioHint(
            text: '$scopeLabel 暂无背景音乐 · 支持 .mp3 / .ogg / .wav / .flac / .m4a',
          )
        else
          Column(
            spacing: 8,
            children: [
              for (final item in bgmItems)
                _AudioTrackRow(
                  entry: item.entry,
                  sourceLabel: item.sourceLabel,
                  isInherited: item.isInherited,
                  isPlaying: activeBgmId == item.entry.customRef,
                  tagSnippet:
                      '<bgm id="${item.entry.customRef}" vol="0.65" fade="1200"/>',
                  onPlayToggle: () => actions.onAuditionCustomAudio?.call(
                    item.entry,
                    storyId: storyIdForAudition,
                  ),
                  onEdit: !item.isInherited && onEditAudio != null
                      ? () => _openEditAudioDialog(context, item.entry)
                      : null,
                  onDelete: !item.isInherited && onDeleteAudio != null
                      ? () => onDeleteAudio!(item.entry)
                      : null,
                ),
            ],
          ),

        // 区段 2：自定义环境声场与音效
        _AudioSectionHeader(
          title: '自定义环境声场与音效',
          subtitle: 'GM 可通过 <amb id="custom:..."/> 循环铺底或 <sfx id="custom:..."/> 瞬发播放',
          count: ambSfxItems.length,
          actionLabel: '导入环境声 / 音效',
          actionKey: const Key('codex-import-amb-sfx-btn'),
          onAction: onImportAudio == null ? null : () => onImportAudio!('amb'),
        ),
        if (ambSfxItems.isEmpty)
          _EmptyAudioHint(
            text: '$scopeLabel 暂无自定义环境声场或音效（内置 38+ 通用声场随时可用，无需重复导入）',
          )
        else
          Column(
            spacing: 8,
            children: [
              for (final item in ambSfxItems)
                _AudioTrackRow(
                  entry: item.entry,
                  sourceLabel: item.sourceLabel,
                  isInherited: item.isInherited,
                  isPlaying: activeAmbIds.contains(item.entry.customRef),
                  tagSnippet: item.entry.isSfx
                      ? '<sfx id="${item.entry.customRef}"/>'
                      : '<amb id="${item.entry.customRef}" vol="0.6"/>',
                  onPlayToggle: () => actions.onAuditionCustomAudio?.call(
                    item.entry,
                    storyId: storyIdForAudition,
                  ),
                  onEdit: !item.isInherited && onEditAudio != null
                      ? () => _openEditAudioDialog(context, item.entry)
                      : null,
                  onDelete: !item.isInherited && onDeleteAudio != null
                      ? () => onDeleteAudio!(item.entry)
                      : null,
                ),
            ],
          ),
      ],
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
          width: 82,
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

class _AudioSectionHeader extends StatelessWidget {
  const _AudioSectionHeader({
    required this.title,
    required this.subtitle,
    required this.count,
    required this.actionLabel,
    required this.actionKey,
    this.onAction,
  });

  final String title;
  final String subtitle;
  final int count;
  final String actionLabel;
  final Key actionKey;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Row(
                spacing: 6,
                children: [
                  Text(
                    title,
                    style: UiText.sans(
                      13.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  Text('$count', style: UiText.mono(11, color: c.faint)),
                ],
              ),
              Text(subtitle, style: UiText.sans(11, color: c.faint)),
            ],
          ),
        ),
        if (onAction != null)
          UiChipButton(
            key: actionKey,
            height: 28,
            onPressed: onAction,
            children: [
              const Icon(Icons.add_rounded, size: 14),
              Text(actionLabel),
            ],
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Text(text, style: UiText.sans(11.5, color: c.faint)),
    );
  }
}

class _AudioTrackRow extends StatelessWidget {
  const _AudioTrackRow({
    required this.entry,
    required this.sourceLabel,
    required this.isInherited,
    required this.isPlaying,
    required this.tagSnippet,
    required this.onPlayToggle,
    this.onEdit,
    this.onDelete,
  });

  final TextCustomAudioEntry entry;
  final String sourceLabel;
  final bool isInherited;
  final bool isPlaying;
  final String tagSnippet;
  final VoidCallback onPlayToggle;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final kindLabel = entry.isBgm
        ? 'BGM'
        : (entry.isSfx ? 'SFX' : (entry.isAmb ? 'AMB' : 'AMB/SFX'));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: isPlaying ? c.accent.withValues(alpha: .5) : c.border,
        ),
      ),
      child: Row(
        spacing: 10,
        children: [
          InkWell(
            onTap: onPlayToggle,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isPlaying ? c.accent : c.control,
                border: Border.all(
                  color: isPlaying ? c.accent : c.border,
                ),
              ),
              child: Icon(
                isPlaying ? Icons.stop_rounded : Icons.play_arrow_rounded,
                size: 17,
                color: isPlaying ? Colors.white : c.ink,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    Flexible(
                      child: Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          13,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                    ),
                    _SmallMetaTag(label: kindLabel),
                    _SmallMetaTag(label: sourceLabel),
                    Text(
                      entry.customRef,
                      style: UiText.mono(10.5, color: c.faint),
                    ),
                  ],
                ),
                Text(
                  entry.note.trim().isNotEmpty
                      ? entry.note.trim()
                      : '暂无 GM 情绪与时机备注',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    11.5,
                    color: entry.note.trim().isNotEmpty ? c.muted : c.faint,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '复制调用标签',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: tagSnippet));
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text('已复制 $tagSnippet'),
                    duration: const Duration(seconds: 2),
                  ),
                );
            },
            icon: Icon(Icons.copy_rounded, size: 15, color: c.muted),
            visualDensity: VisualDensity.compact,
          ),
          if (onEdit != null)
            IconButton(
              tooltip: '编辑音频信息',
              onPressed: onEdit,
              icon: Icon(Icons.edit_outlined, size: 15, color: c.muted),
              visualDensity: VisualDensity.compact,
            ),
          if (onDelete != null)
            IconButton(
              tooltip: '删除音频',
              onPressed: onDelete,
              icon: Icon(Icons.delete_outline_rounded, size: 15, color: c.error),
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }
}

/// 设定集「关联角色」视图（故事专属展示主角+挂载+世界观带入；共享世界观组支持一键勾选常驻角色）。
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
                    ? '勾选加入「${group!.name}」的常驻角色与实体；挂载该世界观组的故事会自动带入其立绘与档案'
                    : '管理本故事的主角、手动参演角色以及随共享世界观组带入的常驻角色',
                style: UiText.sans(11.5, color: c.muted),
              ),
            ),
            UiChipButton(
              height: 28,
              onPressed: () => onOpenPersonaLibrary(null),
              children: const [
                Icon(Icons.groups_outlined, size: 14),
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

/// 设定集左侧栏底部的迷你试听状态条（仅当有 BGM 或 AMB 正在播放时显现）。
class CodexMiniAudioBar extends StatelessWidget {
  const CodexMiniAudioBar({
    super.key,
    required this.soundscape,
    required this.allCustomEntries,
    required this.onStopAll,
  });

  final TextSoundscapeLiveState soundscape;
  final List<TextCustomAudioEntry> allCustomEntries;
  final VoidCallback? onStopAll;

  @override
  Widget build(BuildContext context) {
    final bgm = soundscape.activeBgm;
    final layers = soundscape.activeLayers;
    if (bgm == null && layers.isEmpty) return const SizedBox.shrink();
    final c = context.ui;
    final title = bgm != null
        ? TextSoundscapeCatalog.labelFor(
            bgm.id,
            customEntries: allCustomEntries,
          )
        : TextSoundscapeCatalog.labelFor(
            layers.first.id,
            customEntries: allCustomEntries,
          );
    final subtitle = bgm != null && layers.isNotEmpty
        ? 'BGM + ${layers.length} 轨环境声'
        : (bgm != null ? '正在播放 BGM' : '${layers.length} 轨环境声');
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
            color: soundscape.muted ? c.faint : c.accent,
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
                  soundscape.muted ? '已静音 · $subtitle' : subtitle,
                  style: UiText.sans(10, color: c.faint),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '停止全部声音',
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

class _SmallMetaTag extends StatelessWidget {
  const _SmallMetaTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
      decoration: BoxDecoration(
        color: c.control,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(label, style: UiText.mono(9.5, color: c.muted)),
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
          color: active ? c.accent.withValues(alpha: .16) : c.control,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: active ? c.accent.withValues(alpha: .42) : c.border,
          ),
        ),
        child: Text(
          label,
          style: UiText.sans(
            11,
            weight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? c.accent : c.muted,
          ),
        ),
      ),
    );
  }
}
