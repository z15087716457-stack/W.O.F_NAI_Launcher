import 'dart:convert';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/models/game_project.dart';
import '../game_workshop/game_sounds.dart';
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_inputs.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_slider.dart';
import '../work_library/jacket.dart';
import '../world/world_shelf.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import 'sound_labels.dart';
import 'text_codex_icons.dart';
import 'text_studio_contract.dart';
import 'text_studio_visual_stage.dart';

part 'text_studio_sound_board.dart';

enum CodexSubTab { lore, backdrops, audio, characters }

Future<bool> confirmCodexRemoval(
  BuildContext context,
  String title,
  String name,
  String message,
) async {
  final l = context.l10n;
  final ok = await showStudioDialog<bool>(
    context: context,
    builder: (ctx) => StudioDialogFrame(
      title: title,
      subtitle: name,
      danger: true,
      glyph: UiGlyphs.trash,
      body: Text(
        message,
        style: UiText.sans(13, color: ctx.ui.muted, height: 1.6),
      ),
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
  );
  return ok == true && context.mounted;
}

/// 统一轻量化 `?` 悬浮提示图标（合并作用域说明与 GM 演出标签语法，保持主界面短句克制）。
class CodexHelpTip extends StatelessWidget {
  const CodexHelpTip({super.key, required this.message});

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

Future<({GameProject game, GameScene scene})?> _destination(
  BuildContext context,
  WorldShelf shelf,
  String subtitle, {
  GameTrack? track,
}) {
  final c = context.ui, l = context.l10n;
  final targets = shelf
      .projects()
      .where((p) => p.scenes.isNotEmpty && !p.spoilerFree)
      .toList();
  return showStudioDialog<({GameProject game, GameScene scene})>(
    context: context,
    builder: (ctx) => StudioDialogFrame(
      title: l.gwSoundAdd,
      subtitle: subtitle,
      glyph: track == null ? UiGlyphs.image : soundWaveGlyph,
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (targets.isEmpty)
              Text(l.gwSoundNoGame, style: UiText.sans(13, color: c.muted)),
            for (final p in targets) ...[
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(p.title, style: literaryType(17, c.ink)),
              ),
              for (final scene in p.scenes)
                UiPressable(
                  key: ValueKey('scene-destination-${scene.id}'),
                  onTap: () => Navigator.pop(ctx, (game: p, scene: scene)),
                  builder: (ctx, hover) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: hover ? c.hover : c.card,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Row(
                      spacing: 10,
                      children: [
                        const UiGlyph(UiGlyphs.file, size: 14),
                        Expanded(
                          child: Text(
                            scene.name.isEmpty ? l.gwScene : scene.name,
                            style: UiText.sans(13, color: c.ink),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (track == null
                            ? scene.art != null
                            : scene.sounds.containsKey(track))
                          Flexible(
                            child: Text(
                              track == null
                                  ? l.gwWorldEditImage
                                  : l.gwSoundReplace,
                              style: UiText.sans(11, color: c.goldInk),
                            ),
                          ),
                        UiGlyph(UiGlyphs.arrowRight, color: c.muted, size: 14),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    ),
  );
}

class CodexBackdropsGalleryView extends StatefulWidget {
  const CodexBackdropsGalleryView({
    super.key,
    required this.source,
    required this.shelf,
    required this.defaultBackdropId,
    required this.items,

    required this.imageResolver,
    required this.onImportBackdrop,
    required this.onEditBackdrop,
    required this.onDeleteBackdrop,
    this.onSetDefaultBackdrop,
  });

  final String Function(String) source;
  final WorldShelf? shelf;
  final String? defaultBackdropId;
  final List<TextStageBackdropAsset> items;

  final TextStageImageResolver? imageResolver;
  final VoidCallback? onImportBackdrop;
  final ValueChanged<TextStageBackdropAsset>? onEditBackdrop;
  final ValueChanged<TextStageBackdropAsset>? onDeleteBackdrop;
  final ValueChanged<String>? onSetDefaultBackdrop;

  @override
  State<CodexBackdropsGalleryView> createState() => _BackdropsState();
}

class _BackdropsState extends State<CodexBackdropsGalleryView> {
  String query = '';

  Future<void> _use(TextStageBackdropAsset item) async {
    final shelf = widget.shelf!;
    final choice = await _destination(context, shelf, item.name);
    if (choice == null || !mounted) return;
    final l = context.l10n;
    String message;
    try {
      final saved = await shelf.assignBackdrop(
        choice.game,
        choice.scene,
        widget.source(item.fileName),
      );
      message = saved
          ? '${l.gwSoundAttached} · ${choice.game.title} / ${choice.scene.name}'
          : l.gwConflict;
    } on Exception {
      message = l.ag_attachmentBroken;
    }
    if (mounted) showStudioNotice(context, message);
  }

  Future<void> _edit(TextStageBackdropAsset asset) async {
    final l = context.l10n;
    var name = asset.name, note = asset.note;
    final saved = await showStudioDialog<TextStageBackdropAsset>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        width: 458,
        glyph: UiGlyphs.image,
        title: l.gwBackdropEdit,
        body: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              StudioField(
                label: l.gwSceneName,
                child: StudioTextField(
                  key: const Key('backdrop-name'),
                  initialValue: name,
                  onChanged: (s) => name = s,
                  autofocus: true,
                ),
              ),
              StudioField(
                label: l.gwBackdropNote,
                trailing: l.tools_optional,
                child: StudioTextField(
                  key: const Key('backdrop-note'),
                  initialValue: note,
                  onChanged: (s) => note = s,
                  minLines: 3,
                  maxLines: 6,
                  hint: l.gwBackdropHint,
                ),
              ),
            ],
          ),
        ),
        actions: [
          StudioDialogBtn(
            label: l.common_cancel,
            onPressed: () => Navigator.pop(ctx),
          ),
          StudioDialogBtn(
            label: l.common_save,
            tone: StudioDialogBtnTone.primary,
            onPressed: () => Navigator.pop(
              ctx,
              asset.copyWith(
                name: name.trim().isEmpty ? asset.name : name.trim(),
                note: note.trim(),
              ),
            ),
          ),
        ],
      ),
    );
    if (saved != null && mounted) widget.onEditBackdrop!(saved);
  }

  Widget _card(TextStageBackdropAsset item) {
    final image = widget.imageResolver?.call('', widget.source(item.fileName));
    return _BackdropGalleryCard(
      asset: item,
      onUse: widget.shelf == null ? null : () => _use(item),
      isDefault: widget.defaultBackdropId == item.id,
      image: image,
      onPreview: () => showStudioDialog<void>(
        context: context,
        builder: (_) => _BackdropLightboxDialog(asset: item, image: image),
      ),
      onCopyTag: () {
        Clipboard.setData(
          ClipboardData(text: '<bg id="${item.id}" transition="fade"/>'),
        );
        showStudioNotice(context, context.l10n.gwAssetCopied);
      },
      onSetDefault: widget.onSetDefaultBackdrop == null
          ? null
          : () => widget.onSetDefaultBackdrop!(item.id),
      onEdit: widget.onEditBackdrop == null ? null : () => _edit(item),
      onDelete: widget.onDeleteBackdrop == null
          ? null
          : () async {
              final l = context.l10n;
              if (await confirmCodexRemoval(
                context,
                l.common_confirmDelete,
                item.name,
                l.gwAssetRemoveInfo,
              )) {
                widget.onDeleteBackdrop!(item);
              }
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final needle = query.trim().toLowerCase();
    final items = needle.isEmpty
        ? widget.items
        : [
            for (final b in widget.items)
              if ([
                b.name,
                b.id,
                b.note,
              ].any((s) => s.toLowerCase().contains(needle)))
                b,
          ];
    final search = UiSearchField(
      key: const Key('backdrop-search'),
      height: 32,
      debounce: const Duration(milliseconds: 110),
      value: query,
      hint: l.gwBackdropLookup,
      onChanged: (s) => setState(() => query = s),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final narrow = box.maxWidth < 675;
        final cols = box.maxWidth >= 1100
            ? 3
            : box.maxWidth >= 646
            ? 2
            : 1;
        const gap = 14.0;
        final width = (box.maxWidth - gap * (cols - 1)) / cols;
        return Column(
          key: const Key('codex-backdrops-gallery'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: [
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: Row(
                    spacing: 6,
                    children: [
                      Flexible(
                        child: Text(
                          l.gwArtBackground,
                          style: literaryType(18, c.ink),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (widget.items.isNotEmpty)
                        Text(
                          '${items.length}',
                          style: UiText.mono(11, color: c.muted),
                        ),
                      CodexHelpTip(message: l.gwBackdropGuide),
                    ],
                  ),
                ),
                if (!narrow && widget.items.isNotEmpty)
                  SizedBox(width: 255, child: search),
                if (widget.onImportBackdrop != null)
                  UiBtn(
                    key: const Key('codex-import-backdrop-btn'),
                    tone: UiBtnTone.solid,
                    onTap: widget.onImportBackdrop,
                    children: [
                      const UiGlyph(UiGlyphs.upload, size: 14),
                      Text(l.gwBackdropImport),
                    ],
                  ),
              ],
            ),
            if (narrow && widget.items.isNotEmpty) search,
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 42,
                ),
                child: Column(
                  spacing: 9,
                  children: [
                    UiGlyph(
                      widget.items.isEmpty ? UiGlyphs.image : UiGlyphs.search,
                      size: 25,
                      color: c.faint,
                    ),
                    Text(
                      widget.items.isEmpty
                          ? l.gwBackdropEmpty
                          : l.gwAssetNoMatch,
                      style: UiText.sans(13, color: c.muted),
                    ),
                    if (widget.items.isEmpty)
                      Text(
                        l.gwBackdropFirst,
                        textAlign: TextAlign.center,
                        style: UiText.sans(12, color: c.muted),
                      ),
                  ],
                ),
              )
            else
              Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final item in items)
                    SizedBox(width: width, child: _card(item)),
                ],
              ),
          ],
        );
      },
    );
  }
}

class _BackdropGalleryCard extends StatelessWidget {
  const _BackdropGalleryCard({
    required this.asset,
    this.onUse,
    required this.isDefault,
    required this.image,
    required this.onPreview,
    required this.onCopyTag,
    this.onSetDefault,

    this.onEdit,
    this.onDelete,
  });

  final TextStageBackdropAsset asset;
  final VoidCallback? onUse;
  final bool isDefault;
  final ImageProvider? image;
  final VoidCallback onPreview;
  final VoidCallback onCopyTag;
  final VoidCallback? onSetDefault;

  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    return Container(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDefault ? c.goldInk.withValues(alpha: .62) : c.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                UiPressable(
                  key: ValueKey('world-background-${asset.id}'),
                  onTap: onPreview,
                  builder: (_, hover) => Stack(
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
                      if (hover)
                        const ColoredBox(
                          color: Color(0x27000000),
                          child: Center(
                            child: UiGlyph(
                              UiGlyphs.expand,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (isDefault)
                  Positioned(
                    top: 10,
                    left: 10,
                    child: UiBtn(
                      size: UiBtnSize.small,
                      tone: UiBtnTone.media,
                      tooltip: l.gwBackdropClear,
                      onTap: onSetDefault,
                      children: [
                        const UiGlyph(UiGlyphs.pin, size: 13),
                        Text(l.gwBackdropDefault),
                      ],
                    ),
                  ),
                if (onUse != null)
                  Positioned(
                    bottom: 10,
                    right: 10,
                    child: UiBtn(
                      key: ValueKey('use-background-${asset.id}'),
                      size: UiBtnSize.small,
                      tone: UiBtnTone.media,
                      onTap: onUse,
                      children: [
                        Text(l.gwSoundUse),
                        const UiGlyph(UiGlyphs.chevronRight, size: 11),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 9, 10, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 5,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        asset.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: literaryType(16, c.ink),
                      ),
                    ),
                    if (onEdit != null)
                      UiIconBox(
                        key: ValueKey('edit-background-${asset.id}'),
                        tooltip: l.gwBackdropEdit,
                        glyph: UiGlyphs.pencil,
                        onTap: onEdit,
                        size: 28,
                        glyphSize: 14,
                      ),
                    UiAnchoredMenu(
                      right: true,
                      trigger: (open) => UiIconBox(
                        key: ValueKey('more-background-${asset.id}'),
                        glyph: UiGlyphs.more,
                        onTap: open,
                        tooltip: l.gwShelfIcon,
                        size: 28,
                      ),
                      items: [
                        if (onSetDefault != null)
                          UiMenuItem(
                            label: isDefault
                                ? l.gwBackdropClear
                                : l.gwMakeEntry,
                            glyph: UiGlyphs.pin,
                            onTap: onSetDefault!,
                          ),
                        UiMenuItem(
                          label: l.gwBackdropTag,
                          glyph: UiGlyphs.copy,
                          subtitle: asset.id,
                          onTap: onCopyTag,
                        ),
                        if (onDelete != null)
                          UiMenuItem(
                            label: l.common_delete,
                            glyph: UiGlyphs.trash,
                            divider: true,
                            danger: true,
                            onTap: onDelete!,
                          ),
                      ],
                    ),
                  ],
                ),
                if (asset.note.trim().isNotEmpty)
                  Text(
                    asset.note,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(12, color: c.muted, height: 1.5),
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
    child: UiGlyph(UiGlyphs.image, size: 28, color: c.faint),
  );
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
  bool _reading = true;

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final note = widget.asset.note.trim();
    final missing = Center(
      child: Text(l.gwBackdropMissing, style: UiText.sans(13, color: c.muted)),
    );
    final picture = widget.image == null
        ? missing
        : Image(
            image: widget.image!,
            fit: _reading ? BoxFit.cover : BoxFit.contain,
            errorBuilder: (_, _, _) => missing,
            frameBuilder: (_, image, frame, _) => frame == null
                ? image
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      ImageFiltered(
                        enabled: _reading && _blur,
                        imageFilter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                        child: image,
                      ),
                      if (_reading) ...[
                        ColoredBox(color: Colors.black.withValues(alpha: _dim)),
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 500),
                            child: Padding(
                              padding: const EdgeInsets.all(22),
                              child: Text(
                                note.isEmpty ? l.gwBackdropNoteEmpty : note,
                                key: const Key('backdrop-reading-text'),
                                semanticsLabel:
                                    '${l.gwBackdropText} ${note.isEmpty ? l.gwBackdropNoteEmpty : note}',
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: literaryType(17, Colors.white).copyWith(
                                  height: 1.75,
                                  shadows: const [
                                    Shadow(
                                      color: Colors.black87,
                                      blurRadius: 5,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          );
    final mode = UiSegmented<bool>(
      key: const Key('backdrop-view'),
      values: const [true, false],
      selected: _reading,
      labelOf: (reading) => reading ? l.gwBackdropPreview : l.tools_original,
      onChanged: (v) => setState(() => _reading = v),
    );
    final shade = Row(
      spacing: 10,
      children: [
        Text(l.gwBackdropDim, style: UiText.sans(12, color: c.muted)),
        Expanded(
          child: UiSlider(
            key: const Key('backdrop-dim'),
            compact: true,
            activeColor: c.goldInk,
            value: _dim,
            onChanged: (v) => setState(() => _dim = v),
          ),
        ),
        Text('${(_dim * 100).round()}%', style: UiText.mono(11, color: c.ink)),
      ],
    );
    final blur = UiPressable(
      key: const Key('backdrop-blur'),
      onTap: () => setState(() => _blur = !_blur),
      builder: (_, hover) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Text(
              l.gwBackdropBlur,
              style: UiText.sans(12, color: hover || _blur ? c.ink : c.muted),
            ),
            UiSwitch(value: _blur, activeColor: c.goldInk),
          ],
        ),
      ),
    );
    return StudioDialogFrame(
      width: 800,
      title: widget.asset.name,
      bodyPadding: EdgeInsets.zero,
      body: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRect(child: picture),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: LayoutBuilder(
                builder: (_, box) {
                  final controls = IgnorePointer(
                    ignoring: !_reading,
                    child: Opacity(opacity: _reading ? 1 : .4, child: shade),
                  );
                  final depth = IgnorePointer(
                    ignoring: !_reading,
                    child: Opacity(opacity: _reading ? 1 : .4, child: blur),
                  );
                  if (box.maxWidth >= 600) {
                    return Row(
                      spacing: 24,
                      children: [
                        mode,
                        Expanded(child: controls),
                        depth,
                      ],
                    );
                  }
                  return Column(
                    spacing: 12,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        children: [mode, depth],
                      ),
                      controls,
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Preview and mix the shared sound library or the current project's tracks.
class CodexAudioLibraryView extends StatefulWidget {
  const CodexAudioLibraryView({
    super.key,
    required this.scopeLabel,
    required this.source,

    required this.soundscape,
    required this.actions,
    required this.items,
    required this.onEditAudio,
    required this.onDeleteAudio,

    this.generalAssets = TextGeneralAssetPool.empty,
    this.groupIdForScope,
  });

  final String scopeLabel;
  final String Function(String) source;
  final TextSoundscapeLiveState soundscape;
  final TextStudioActions actions;
  final List<TextCustomAudioEntry> items;
  final ValueChanged<TextCustomAudioEntry>? onEditAudio;
  final ValueChanged<TextCustomAudioEntry>? onDeleteAudio;
  bool get isGeneralPool => groupIdForScope == null;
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
    required this.track,
    required this.categoryLabel,
    required this.note,
    required this.gainDb,
    required this.autoNormalize,
    required this.tagSnippet,
    required this.isBaseCustom,
    required this.isPlaying,
    required this.source,
    this.builtinSpec,
    this.builtinOverride,
    this.customEntry,
  });

  final String tileKey;
  final String displayId;
  final String name;
  final GameTrack track;
  final String categoryLabel;
  final String note;
  final double gainDb;
  final bool autoNormalize;
  final String tagSnippet;
  final bool isBaseCustom;
  final bool isPlaying;
  final String source;
  bool get isBuiltin => builtinSpec != null;
  bool get isReplaced => builtinOverride?.hasReplacedFile ?? false;
  bool get modified =>
      builtinOverride?.hasAnyCustomization ??
      (gainDb.abs() >= .05 || !autoNormalize);
  String get categoryId => builtinSpec?.category.name ?? 'personal';
  final TextSoundAssetSpec? builtinSpec;
  final TextBaseSoundOverride? builtinOverride;
  final TextCustomAudioEntry? customEntry;
}

class _CodexAudioLibraryViewState extends State<CodexAudioLibraryView> {
  _AudioScopeTab _scopeTab = _AudioScopeTab.base;
  String? _categoryFilter;
  GameTrack? _kindFilter;
  String _searchQuery = '';
  String? _selectedTileKey;

  final _inspector = GlobalKey();
  Map<String, _Envelope> _traces = const {};
  final _samples = <String, Future<List<int>>>{};
  bool _allLoops = false;
  String _notice = '';
  void _refresh(VoidCallback update) => setState(update);

  @override
  void initState() {
    super.initState();
    if (widget.isGeneralPool) {
      _builtInWaves.then((traces) {
        if (mounted) {
          setState(() => _traces = traces);
        }
      });
    }
  }

  void _select(_CompactAudioItem item) {
    setState(() {
      _syncedInspKey = null;
      _selectedTileKey = _selectedTileKey == item.tileKey ? null : item.tileKey;
    });
    if (_selectedTileKey != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final inspector = _inspector.currentContext;
        if (inspector != null) {
          Scrollable.ensureVisible(
            inspector,
            alignment: .25,
            duration: MediaQuery.disableAnimationsOf(inspector)
                ? Duration.zero
                : const Duration(milliseconds: 160),
          );
        }
      });
    }
  }

  final TextEditingController _inspNameCtrl = TextEditingController();
  final TextEditingController _inspNoteCtrl = TextEditingController();
  (String, String, String)? _syncedInspKey;

  @override
  void dispose() {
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
      _categoryFilter = null;
      _kindFilter = null;
      _searchQuery = '';
      _allLoops = false;
    }
  }

  _CompactAudioItem _custom(TextCustomAudioEntry entry, {required bool base}) {
    final id = entry.customRef;
    return _CompactAudioItem(
      tileKey: '${base ? 'base_custom' : 'custom'}:${entry.id}',
      displayId: id,
      name: entry.name,
      track: entry.isBgm
          ? GameTrack.music
          : entry.isSfx
          ? GameTrack.effect
          : GameTrack.atmosphere,
      categoryLabel: base ? context.l10n.gwAudioUser : widget.scopeLabel,
      note: entry.note,
      gainDb: entry.gainDb,
      autoNormalize: entry.autoNormalize,
      tagSnippet: entry.isBgm
          ? '<bgm id="$id" vol="0.65" fade="1200"/>'
          : entry.isSfx
          ? '<sfx id="$id"/>'
          : '<amb id="$id" vol="0.6"/>',
      isBaseCustom: base,
      isPlaying: widget.soundscape.previewingId == id,
      source: base ? entry.fileName : widget.source(entry.fileName),
      customEntry: entry,
    );
  }

  List<_CompactAudioItem> _buildBaseSoundItems() {
    final overrides = widget.generalAssets.builtinSoundOverrides;
    final items = [
      for (final e in widget.generalAssets.baseAudioEntries)
        _custom(e, base: true),
    ];
    for (final spec in [...kTextBuiltinAmbSounds, ...kTextBuiltinSfxSounds]) {
      final ov = overrides[spec.id];
      if (ov?.hidden ?? false) continue;
      items.add(
        _CompactAudioItem(
          tileKey: 'builtin:${spec.id}',
          displayId: spec.id,
          name: studioSoundName(context, spec.id, builtinOverrides: overrides),
          track: spec.isAmbience ? GameTrack.atmosphere : GameTrack.effect,
          categoryLabel: soundGroupName(context, spec.category),
          note: ov?.customNote?.trim() ?? '',
          gainDb: ov?.gainDb ?? 0,
          autoNormalize: ov?.autoNormalize ?? true,
          tagSnippet: spec.isAmbience
              ? '<amb id="${spec.id}" vol="0.6"/>'
              : '<sfx id="${spec.id}"/>',
          isBaseCustom: false,
          isPlaying: widget.soundscape.previewingId == spec.id,
          source: (ov?.hasReplacedFile ?? false)
              ? ov!.customFileName!
              : spec.assetPath,
          builtinSpec: spec,
          builtinOverride: ov,
        ),
      );
    }
    return items;
  }

  void _syncInspectorFields(_CompactAudioItem? item) {
    if (item == null) {
      _syncedInspKey = null;
      return;
    }
    final fields = (item.tileKey, item.name, item.note);
    if (_syncedInspKey != fields) {
      _syncedInspKey = fields;
      _inspNameCtrl.text = item.name;
      _inspNoteCtrl.text = item.note;
    }
  }

  void _auditionItem(_CompactAudioItem item) {
    if (item.isPlaying) {
      widget.actions.onStopSoundscapePreview?.call();
    } else if (item.isBuiltin) {
      widget.actions.onAuditionBuiltinSound?.call(item.displayId);
    } else {
      widget.actions.onAuditionCustomAudio?.call(
        item.customEntry!.copyWith(fileName: item.source),
      );
    }
  }

  void _updateCustom(_CompactAudioItem item, TextCustomAudioEntry value) {
    final save = item.isBaseCustom
        ? widget.actions.onUpdateBaseAudio
        : widget.onEditAudio;
    save?.call(value);
  }

  void _saveInspectorText(_CompactAudioItem item) {
    final name = _inspNameCtrl.text.trim(), note = _inspNoteCtrl.text.trim();
    if (name == item.name && note == item.note) return;
    if (item.builtinSpec case final spec?) {
      final resetName =
          name.isEmpty || name == defaultSoundLabel(context, spec);
      widget.actions.onUpdateBuiltinSoundOverride?.call(
        spec.id,
        (cur) => cur.copyWith(
          customLabelZh: resetName ? null : name,
          clearCustomLabelZh: resetName,
          customNote: note.isEmpty ? null : note,
          clearCustomNote: note.isEmpty,
        ),
      );
    } else {
      _updateCustom(
        item,
        item.customEntry!.copyWith(
          name: name.isEmpty ? item.name : name,
          note: note,
        ),
      );
    }
  }

  void _updateMix(_CompactAudioItem item, {double? gain, bool? normalize}) {
    if (item.isBuiltin) {
      widget.actions.onUpdateBuiltinSoundOverride?.call(
        item.displayId,
        (cur) => cur.copyWith(gainDb: gain, autoNormalize: normalize),
      );
    } else {
      _updateCustom(
        item,
        item.customEntry!.copyWith(gainDb: gain, autoNormalize: normalize),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final soundscape = widget.soundscape;
    final showingBase =
        widget.isGeneralPool && _scopeTab == _AudioScopeTab.base;
    final baseItems = widget.isGeneralPool
        ? _buildBaseSoundItems()
        : const <_CompactAudioItem>[];
    final customItems = [for (final e in widget.items) _custom(e, base: false)];
    final activeSource = showingBase ? baseItems : customItems;
    final l = context.l10n;
    final categories = <String?, String>{
      null: l.wlAll,
      for (final it in activeSource) it.categoryId: it.categoryLabel,
      if (showingBase && activeSource.any((it) => it.modified))
        'modified': l.gwAudioModified,
    };
    if (!categories.containsKey(_categoryFilter)) _categoryFilter = null;

    final q = _searchQuery.trim().toLowerCase();
    final filtered = activeSource
        .where((it) {
          if (_kindFilter != null && it.track != _kindFilter) return false;
          if (_categoryFilter == 'modified') {
            if (!it.modified) return false;
          } else if (_categoryFilter != null &&
              it.categoryId != _categoryFilter) {
            return false;
          }
          return q.isEmpty ||
              [
                it.name,
                it.displayId,
                it.note,
                it.builtinSpec?.labelEn ?? '',
              ].any((text) => text.toLowerCase().contains(q));
        })
        .toList(growable: false);

    final selectedItem = _selectedTileKey == null
        ? null
        : activeSource
              .where((it) => it.tileKey == _selectedTileKey)
              .firstOrNull;
    _syncInspectorFields(selectedItem);

    final hiddenBuiltinCount = widget.generalAssets.hiddenBuiltinIds.length;

    final loops = [
      for (final item in filtered)
        if (item.track != GameTrack.effect) item,
    ];
    final hits = [
      for (final item in filtered)
        if (item.track == GameTrack.effect) item,
    ];
    final canCollapse =
        loops.length > 4 &&
        _searchQuery.isEmpty &&
        _categoryFilter == null &&
        _kindFilter == null;

    void tab(_AudioScopeTab value) => setState(() {
      _scopeTab = value;
      _categoryFilter = null;
      _kindFilter = null;
      _selectedTileKey = null;
      _notice = '';
      _searchQuery = '';
      _allLoops = false;
    });
    final a = widget.actions;
    final tabs = Wrap(
      spacing: 7,
      runSpacing: 7,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (widget.isGeneralPool) ...[
          for (final (value, label, count) in [
            (_AudioScopeTab.base, l.gwSoundBase, baseItems.length),
            (_AudioScopeTab.custom, l.gwSoundCustom, customItems.length),
          ])
            UiPressable(
              key: Key('codex-audio-tab-${value.name}'),
              onTap: () => tab(value),
              builder: (_, hover) {
                final active = value == _scopeTab;
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: active
                            ? c.ink
                            : hover
                            ? c.strong
                            : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                  ),
                  child: Row(
                    spacing: 6,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: UiText.sans(
                          13,
                          color: active || hover ? c.ink : c.muted,
                          weight: active ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                      Text('$count', style: UiText.mono(11, color: c.muted)),
                    ],
                  ),
                );
              },
            ),
          CodexHelpTip(
            key: const Key('codex-audio-scope-help-tip'),
            message: l.gwSoundScope,
          ),
        ] else
          Text(l.gwShelfAudio, style: literaryType(19, c.ink)),
      ],
    );
    final tools = Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (soundscape.previewingId != null)
          UiIconBox(
            key: const Key('codex-mixer-stop-preview-btn'),
            tooltip: l.gwSoundStop,
            glyph: UiGlyphs.stop,
            onTap: a.onStopSoundscapePreview,
          ),
        UiIconBox(
          key: const Key('codex-mixer-mute-btn'),
          tooltip: soundscape.muted ? l.gwSoundOn : l.gwSoundOff,
          color: soundscape.muted ? c.goldInk : c.muted,
          glyph: soundscape.muted
              ? 'M3 9h4l5-4v14l-5-4H3zM16 10l5 5M21 10l-5 5'
              : 'M3 9h4l5-4v14l-5-4H3zM16 9q3 3 0 6M19 6q6 6 0 12',
          onTap: () => a.onSoundscapeSetMuted?.call(!soundscape.muted),
        ),
        if (showingBase && hiddenBuiltinCount > 0)
          UiBtn(
            key: const Key('codex-restore-removed-builtins-btn'),
            tone: UiBtnTone.ghost,
            onTap: a.onRestoreAllRemovedBuiltinSounds,
            children: [
              Text('${l.gwAudioRestoreRemoved} ($hiddenBuiltinCount)'),
            ],
          ),
        if (a.onImportScopedAudio != null)
          UiBtn(
            key: Key(
              showingBase
                  ? 'codex-import-base-audio-btn'
                  : 'codex-import-amb-sfx-btn',
            ),
            tone: UiBtnTone.solid,
            onTap: () => a.onImportScopedAudio!(
              base: showingBase,
              groupId: widget.groupIdForScope,
            ),
            children: [
              const UiGlyph(UiGlyphs.upload, size: 14),
              Text(l.gwSoundLoad),
            ],
          ),
      ],
    );

    return Column(
      key: const Key('codex-audio-library'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 17,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 14,
          runSpacing: 10,
          children: [tabs, tools],
        ),
        LayoutBuilder(
          key: const Key('codex-unified-audio-mixer'),
          builder: (ctx, box) {
            final sliders = [
              _CodexBusSlider(
                key: const Key('codex-mixer-bgm-slider'),
                title: 'BGM',

                value: soundscape.bgmVolume,
                muted: soundscape.muted,
                onChanged: (v) =>
                    widget.actions.onSoundscapeSetBgmVolume?.call(v),
              ),
              _CodexBusSlider(
                key: const Key('codex-mixer-amb-slider'),
                title: l.rpAmbience,

                value: soundscape.ambVolume,
                muted: soundscape.muted,
                onChanged: (v) =>
                    widget.actions.onSoundscapeSetAmbVolume?.call(v),
              ),
              _CodexBusSlider(
                key: const Key('codex-mixer-sfx-slider'),
                title: l.rpEffects,

                value: soundscape.sfxVolume,
                muted: soundscape.muted,
                onChanged: (v) =>
                    widget.actions.onSoundscapeSetSfxVolume?.call(v),
              ),
            ];

            return box.maxWidth >= 692
                ? Row(
                    spacing: 26,
                    children: [
                      for (final slider in sliders) Expanded(child: slider),
                    ],
                  )
                : Column(spacing: 5, children: sliders);
          },
        ),
        if (activeSource.length > 4 || showingBase) ...[
          LayoutBuilder(
            builder: (ctx, box) {
              final lookup = UiSearchField(
                value: _searchQuery,
                hint: l.gwSoundLookup,
                onChanged: (q) => setState(() => _searchQuery = q),
              );
              final filters = Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                runSpacing: 5,
                children: [
                  if (categories.length > 2)
                    UiAnchoredMenu(
                      trigger: (open) => UiBtn(
                        key: const Key('codex-audio-categories'),
                        tone: UiBtnTone.ghost,
                        onTap: open,
                        children: [
                          Text(categories[_categoryFilter]!),
                          const UiGlyph(UiGlyphs.chevronDown, size: 10),
                        ],
                      ),
                      items: [
                        for (final entry in categories.entries)
                          UiMenuItem(
                            key: ValueKey(
                              'codex-audio-category-${entry.key ?? 'all'}',
                            ),
                            label: entry.value,
                            checked: entry.key == _categoryFilter,
                            onTap: () =>
                                setState(() => _categoryFilter = entry.key),
                          ),
                      ],
                    ),
                  Wrap(
                    key: const Key('codex-audio-kind-legend'),
                    spacing: 4,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final (track, key, label, color) in [
                        if (!showingBase ||
                            activeSource.any(
                              (it) => it.track == GameTrack.music,
                            ))
                          (GameTrack.music, 'bgm', 'BGM', c.accent),
                        (GameTrack.atmosphere, 'amb', l.rpAmbience, c.ok),
                        (GameTrack.effect, 'sfx', l.rpEffects, c.goldInk),
                      ])
                        _AudioKindLegendChip(
                          key: Key('codex-audio-legend-$key'),
                          label: label,
                          color: color,
                          active: _kindFilter == track,
                          dimmed: _kindFilter != null && _kindFilter != track,
                          onTap: () => setState(
                            () => _kindFilter = _kindFilter == track
                                ? null
                                : track,
                          ),
                        ),
                    ],
                  ),
                ],
              );
              if (box.maxWidth < 585) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [lookup, filters],
                );
              }
              return Row(
                spacing: 12,
                children: [
                  Expanded(child: filters),
                  SizedBox(width: 275, child: lookup),
                ],
              );
            },
          ),
        ],
        if (_notice.isNotEmpty)
          Text(_notice, style: UiText.sans(12, color: c.muted)),
        if (filtered.isEmpty)
          _EmptyAssetHint(
            text: activeSource.isEmpty ? l.gwSoundEmpty : l.gwAssetNoMatch,
          ),
        if (selectedItem != null)
          KeyedSubtree(
            key: _inspector,
            child: _buildAudioInspector(context, selectedItem),
          ),
        if (loops.isNotEmpty) ...[
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Text(
                  _kindFilter == GameTrack.music
                      ? l.gwSoundLoop
                      : loops.any((e) => e.track == GameTrack.music)
                      ? '${l.gwAudioMusic} · ${l.gwAudioAmb}'
                      : l.gwSoundAmbient,
                  style: UiText.sans(14, color: c.ink, weight: FontWeight.w600),
                ),
              ),
              if (canCollapse)
                UiBtn(
                  size: UiBtnSize.small,
                  tone: UiBtnTone.ghost,
                  key: const Key('sound-more-loops'),
                  onTap: () => setState(() => _allLoops = !_allLoops),
                  children: [
                    Text(
                      _allLoops
                          ? l.gwSoundLess
                          : '${l.gwSoundAll} ${loops.length}',
                    ),
                    UiGlyph(
                      _allLoops ? UiGlyphs.chevronUp : UiGlyphs.chevronDown,
                      size: 11,
                    ),
                  ],
                ),
            ],
          ),
          LayoutBuilder(
            builder: (ctx, box) {
              final width = box.maxWidth < 656
                  ? box.maxWidth
                  : (box.maxWidth - 14) / 2;
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  for (final item
                      in canCollapse && !_allLoops ? loops.take(4) : loops)
                    SizedBox(width: width, child: _musicTile(item, loop: true)),
                ],
              );
            },
          ),
        ],
        if (hits.isNotEmpty) ...[
          Row(
            spacing: 8,
            children: [
              Text(
                l.gwSoundShort,
                style: UiText.sans(14, color: c.ink, weight: FontWeight.w600),
              ),
              Text('${hits.length}', style: UiText.mono(11, color: c.muted)),
              Expanded(
                child: Text(
                  l.gwSoundReady,
                  style: UiText.sans(11.5, color: c.muted),
                  textAlign: TextAlign.right,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: c.card,
              border: Border.all(color: c.line),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                for (final item in hits) ...[
                  if (item != hits.first)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      child: Divider(height: 1, color: c.line),
                    ),
                  _musicTile(item, loop: false),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  void _replace(_CompactAudioItem item) {
    final a = widget.actions;
    if (item.isBuiltin) {
      a.onReplaceBuiltinSoundFile?.call(item.displayId);
    } else if (item.isBaseCustom) {
      a.onReplaceBaseAudioFile?.call(item.customEntry!.id);
    } else {
      a.onReplaceScopedAudioFile?.call(
        audioId: item.customEntry!.id,
        groupId: widget.groupIdForScope,
        isGeneral: widget.isGeneralPool,
      );
    }
  }

  Future<void> _remove(_CompactAudioItem item) async {
    final l = context.l10n;
    if (!item.isBuiltin &&
        !await confirmCodexRemoval(
          context,
          l.common_confirmDelete,
          item.name,
          l.gwAssetRemoveInfo,
        )) {
      return;
    }
    final a = widget.actions;
    if (item.isBuiltin) {
      a.onUpdateBuiltinSoundOverride?.call(
        item.displayId,
        (cur) => cur.copyWith(hidden: true),
      );
    } else if (item.isBaseCustom) {
      a.onDeleteBaseAudio?.call(item.customEntry!.id);
    } else {
      widget.onDeleteAudio?.call(item.customEntry!);
    }
    setState(() => _selectedTileKey = null);
  }

  Widget _buildAudioInspector(BuildContext context, _CompactAudioItem item) {
    final c = context.ui, l = context.l10n;
    final gain = item.gainDb;
    final identity = TapRegion(
      onTapOutside: (_) => _saveInspectorText(item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          StudioField(
            label: l.gwSoundTitle,
            child: StudioTextField(
              key: const Key('codex-audio-name'),
              controller: _inspNameCtrl,
              onSubmitted: (_) => _saveInspectorText(item),
            ),
          ),
          StudioField(
            label: l.gwAudioNote,
            trailing: l.tools_optional,
            child: StudioTextField(
              key: const Key('codex-audio-note'),
              controller: _inspNoteCtrl,
              minLines: 2,
              maxLines: 4,
              onSubmitted: (_) => _saveInspectorText(item),
            ),
          ),
        ],
      ),
    );
    final mix = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        if (item.customEntry case final entry?)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final (kind, title, track) in [
                ('bgm', 'BGM', GameTrack.music),
                ('amb', l.rpAmbience, GameTrack.atmosphere),
                ('sfx', l.rpEffects, GameTrack.effect),
              ])
                UiBtn(
                  key: ValueKey('audio-mode-$kind'),
                  size: UiBtnSize.small,
                  tone: item.track == track
                      ? UiBtnTone.solid
                      : UiBtnTone.normal,
                  onTap: () =>
                      _updateCustom(item, entry.copyWith(kindHint: kind)),
                  children: [Text(title)],
                ),
            ],
          ),
        Column(
          spacing: 5,
          children: [
            Row(
              spacing: 6,
              children: [
                Expanded(
                  child: Text(
                    l.gwAudioDb,
                    style: UiText.sans(12, color: c.ink),
                  ),
                ),
                Text(
                  '${gain > 0 ? '+' : ''}${gain.toStringAsFixed(1)} dB',
                  style: UiText.mono(12, color: c.ink),
                ),
                if (gain.abs() >= .05)
                  UiIconBox(
                    key: const Key('codex-audio-gain-reset-btn'),
                    glyph: UiGlyphs.undo,
                    size: 22,
                    glyphSize: 14,
                    tooltip: l.common_reset,
                    onTap: () => _updateMix(item, gain: 0),
                  ),
              ],
            ),
            UiSlider(
              key: const Key('codex-audio-gain-slider'),
              activeColor: c.goldInk,
              divisions: 36,
              value: ((gain + 12) / 18).clamp(0, 1),
              onChanged: (v) =>
                  _updateMix(item, gain: (v * 36).round() / 2 - 12),
            ),
          ],
        ),
        UiPressable(
          key: const Key('codex-audio-auto-normalize-toggle'),
          onTap: () => _updateMix(item, normalize: !item.autoNormalize),
          builder: (_, hover) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: hover ? c.hover : c.control,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              spacing: 6,
              children: [
                Expanded(
                  child: Row(
                    spacing: 6,
                    children: [
                      Flexible(
                        child: Text(
                          l.gwAudioNormalize,
                          style: UiText.sans(12, color: c.ink),
                        ),
                      ),
                      CodexHelpTip(message: l.gwAudioNormalizeHint),
                    ],
                  ),
                ),
                UiSwitch(value: item.autoNormalize, activeColor: c.goldInk),
              ],
            ),
          ),
        ),
        Row(
          spacing: 9,
          children: [
            Text(
              item.isReplaced ? l.gwAudioReplaced : l.gwAudioSource,
              style: UiText.sans(
                11.5,
                color: item.isReplaced ? c.goldInk : c.muted,
              ),
            ),
            Expanded(
              child: Text(
                item.source.split('/').last,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.mono(11, color: c.muted),
              ),
            ),
          ],
        ),
      ],
    );
    return Container(
      key: const Key('codex-audio-inspector'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: c.card,
        border: Border.all(color: c.strong),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Row(
            spacing: 4,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: literaryType(17, c.ink),
                    ),
                    Text(
                      '${item.categoryLabel}   ·   ${item.displayId}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(11.5, color: c.muted),
                    ),
                  ],
                ),
              ),
              UiBtn(
                size: UiBtnSize.small,
                onTap: () => _auditionItem(item),
                children: [
                  UiGlyph(
                    item.isPlaying ? UiGlyphs.stop : UiGlyphs.play,
                    size: 13,
                  ),
                  Text(item.isPlaying ? l.gwSoundStop : l.gwSoundPreview),
                ],
              ),
              UiIconBox(
                key: const Key('codex-audio-inspector-close'),
                glyph: UiGlyphs.close,
                size: 28,
                tooltip: l.common_close,
                onTap: () => setState(() => _selectedTileKey = null),
              ),
            ],
          ),
          Divider(height: 1, color: c.line),
          LayoutBuilder(
            builder: (_, box) => box.maxWidth >= 580
                ? Row(
                    spacing: 26,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: identity),
                      Expanded(child: mix),
                    ],
                  )
                : Column(
                    spacing: 14,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [identity, mix],
                  ),
          ),
          Row(
            spacing: 6,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    UiBtn(
                      key: const Key('codex-audio-replace-btn'),
                      size: UiBtnSize.small,
                      onTap: () => _replace(item),
                      children: [
                        const UiGlyph(UiGlyphs.upload, size: 13),
                        Text(l.gwAudioReplace),
                      ],
                    ),
                    UiBtn(
                      size: UiBtnSize.small,
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: item.tagSnippet));
                        showStudioNotice(context, l.gwAssetCopied);
                      },
                      children: [
                        const UiGlyph(UiGlyphs.copy, size: 13),
                        Text(l.gwAudioCopyTag),
                      ],
                    ),
                    if (item.isBuiltin && item.modified)
                      UiBtn(
                        key: const Key('codex-audio-restore-builtin-btn'),
                        size: UiBtnSize.small,
                        tone: UiBtnTone.ghost,
                        onTap: () => widget.actions.onRestoreBuiltinSoundDefault
                            ?.call(item.displayId),
                        children: [
                          const UiGlyph(UiGlyphs.undo, size: 13),
                          Text(l.gwAudioRestore),
                        ],
                      ),
                  ],
                ),
              ),
              UiIconBox(
                key: const Key('codex-audio-delete-btn'),
                tooltip: item.isBuiltin ? l.gwAudioHide : l.common_delete,
                glyph: item.isBuiltin ? UiGlyphs.eyeOff : UiGlyphs.trash,
                onTap: () => _remove(item),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CodexBusSlider extends StatelessWidget {
  const _CodexBusSlider({
    super.key,
    required this.title,
    required this.value,
    required this.muted,
    required this.onChanged,
  });

  final String title;
  final double value;
  final bool muted;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Row(
      spacing: 7,
      children: [
        SizedBox(
          width: 76,
          child: Text(
            title,
            style: UiText.sans(
              12,
              color: muted ? c.faint : c.ink,
              weight: FontWeight.w500,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Expanded(
          child: UiSlider(
            value: value,
            activeColor: muted ? c.faint : c.goldInk,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 35,
          child: Text(
            '${(value * 100).round()}%',
            textAlign: TextAlign.right,
            style: UiText.mono(11, color: c.muted),
          ),
        ),
      ],
    );
  }
}

class _EmptyAssetHint extends StatelessWidget {
  const _EmptyAssetHint({required this.text});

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

    required this.group,

    required this.imageResolver,

    required this.onToggleGroupPersona,
    required this.onOpenPersonaLibrary,
  });

  final List<TextPersona> personas;

  final TextLorebookGroup group;

  final TextStageImageResolver? imageResolver;

  final ValueChanged<String>? onToggleGroupPersona;
  final ValueChanged<String?> onOpenPersonaLibrary;

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;

    return Column(
      key: const Key('codex-linked-characters'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l.gwAssetCastHint,
                style: UiText.sans(11.5, color: c.muted),
              ),
            ),
            UiBtn(
              size: UiBtnSize.small,
              onTap: () => onOpenPersonaLibrary(null),
              children: [
                const TextCodexIcon.personas(size: 14.5),
                Text(l.gwShelfCast),
                const UiGlyph(UiGlyphs.arrowRight, size: 13),
              ],
            ),
          ],
        ),
        if (personas.isEmpty)
          _EmptyAssetHint(text: l.gwAssetCastEmpty)
        else
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final p in personas)
                Builder(
                  builder: (_) {
                    final isGroupLinked = group.linkedPersonaIds.contains(p.id);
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
                          color: isGroupLinked
                              ? c.goldInk.withValues(alpha: .42)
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
                                      p.name.isEmpty
                                          ? '?'
                                          : p.name.characters.first,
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
                                  p.hasStageAssets
                                      ? '$spriteCount · ${l.gwAssetCastImages}'
                                      : l.gwAssetCastPlain,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.sans(11, color: c.muted),
                                ),
                              ],
                            ),
                          ),
                          if (onToggleGroupPersona != null)
                            UiBtn(
                              key: Key('codex-world-persona-toggle-${p.id}'),
                              size: UiBtnSize.small,
                              tone: isGroupLinked
                                  ? UiBtnTone.solid
                                  : UiBtnTone.normal,
                              onTap: () => onToggleGroupPersona!(p.id),
                              children: [
                                UiGlyph(
                                  isGroupLinked
                                      ? UiGlyphs.check
                                      : UiGlyphs.plus,
                                  size: 13,
                                ),
                                Text(
                                  isGroupLinked
                                      ? l.gwAssetLinked
                                      : l.gwAssetLink,
                                ),
                              ],
                            )
                          else
                            UiBtn(
                              size: UiBtnSize.small,
                              onTap: () => onOpenPersonaLibrary(p.id),
                              children: [Text(l.gwAssetView)],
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
    final l = context.l10n;
    final title = studioSoundName(
      context,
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
          UiGlyph(
            soundWaveGlyph,
            size: 16,
            color: soundscape.muted ? c.faint : c.ok,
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
                  soundscape.muted
                      ? '${l.gwSoundOff} · ${l.gwAudioPreviewing}'
                      : l.gwAudioPreviewing,
                  style: UiText.sans(10, color: c.faint),
                ),
              ],
            ),
          ),
          UiIconBox(
            tooltip: context.l10n.gwSoundStop,
            onTap: onStopAll,
            glyph: UiGlyphs.stop,
            size: 26,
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
    return UiPressable(
      onTap: onTap,
      builder: (ctx, hover) => AnimatedOpacity(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 120),
        opacity: dimmed && !hover ? .7 : 1,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? c.raised
                : hover
                ? c.hover
                : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: active ? c.strong : Colors.transparent),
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
                  11.5,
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
