import 'package:flutter/material.dart';

import '../../../data/models/text_studio/text_narrative_stage_parser.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../core/utils/localization_extension.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_anchored_menu.dart';
import 'rp_controls.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import 'text_studio_character_workbench.dart';
import 'text_studio_contract.dart';
import 'text_studio_visual_stage.dart';

/// 右侧参数面板内的「视觉舞台素材」管理区（纯 Flutter，零 Riverpod / 平台插件依赖）。
///
/// 管理当前故事专属的：
/// - 角色立绘（单图差分 / Galgame 身体+头分层 + 水平镜像 + 共享胸像焦点）
/// - 道具 / 异象 / 半屏巨物
/// - 场景背景图（支持 `fade` / `black` / `blur` 实时预览）
class TextStudioVisualPanel extends StatefulWidget {
  const TextStudioVisualPanel({
    super.key,
    required this.story,
    this.personas = const [],
    this.lorebookGroups = const [],
    this.effectiveBackdrops,
    required this.liveSnapshot,
    required this.imageResolver,
    required this.actions,
  });

  final TextStory story;
  final List<TextPersona> personas;
  final List<TextLorebookGroup> lorebookGroups;
  final List<TextStageBackdropAsset>? effectiveBackdrops;
  final TextStageVisualSnapshot liveSnapshot;
  final TextStageImageResolver? imageResolver;
  final TextStudioActions actions;

  @override
  State<TextStudioVisualPanel> createState() => _TextStudioVisualPanelState();
}

enum _VisualPanelTab { persons, props, backdrops }

class _TextStudioVisualPanelState extends State<TextStudioVisualPanel> {
  var _expanded = false;
  var _tab = _VisualPanelTab.persons;
  String? _selectedLiveEntityId;

  bool get _withMedia =>
      (widget.effectiveBackdrops?.isNotEmpty ?? false) ||
      widget.story.hasAnyVisualStageAssets(
        widget.personas,
        lorebookGroups: widget.lorebookGroups,
      );

  @override
  void initState() {
    super.initState();
    _expanded = _withMedia;
  }

  @override
  void didUpdateWidget(covariant TextStudioVisualPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.story.id != widget.story.id) {
      _expanded = _withMedia;
      _selectedLiveEntityId = null;
      _tab = _VisualPanelTab.persons;
    }
  }

  String _slugify(String raw, String fallbackPrefix) {
    final ascii = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (ascii.isNotEmpty) {
      return ascii.length > 24 ? ascii.substring(0, 24) : ascii;
    }
    return '${fallbackPrefix}_${DateTime.now().millisecondsSinceEpoch % 100000}';
  }

  Future<void> _openCreateEntityDialog({
    required TextStageEntityKind initialKind,
  }) async {
    final l = context.l10n;
    final reduceAnimations = studioDialogReduceAnimations(context);
    final nameCtrl = TextEditingController();
    final idCtrl = TextEditingController();
    var kind = initialKind;
    var layered = false;

    final created = await showStudioDialog<TextStageEntity>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => StudioDialogFrame(
          width: 420,
          glyph: initialKind == TextStageEntityKind.person
              ? UiGlyphs.userPlus
              : UiGlyphs.box,
          title: initialKind == TextStageEntityKind.person
              ? l.rpStageNewPerson
              : l.rpStageNewProp,
          body: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                StudioField(
                  label: l.rpStageLabel,
                  child: StudioTextField(
                    controller: nameCtrl,
                    autofocus: true,
                    onChanged: (_) => setModal(() {}),
                  ),
                ),
                StudioField(
                  label: l.roleStageId,
                  child: StudioTextField(
                    controller: idCtrl,
                    mono: true,
                    hint: l.roleAuto,
                  ),
                ),
                UiSegmented<TextStageEntityKind>(
                  values: TextStageEntityKind.values,
                  selected: kind,
                  expand: true,
                  height: 30,
                  itemPadding: 5,
                  labelOf: (k) => switch (k) {
                    TextStageEntityKind.person => l.roleCast,
                    TextStageEntityKind.prop => l.roleProp,
                    TextStageEntityKind.giant => l.roleGiant,
                  },
                  onChanged: (k) => setModal(() => kind = k),
                ),
                if (kind == TextStageEntityKind.person)
                  _layerMode(
                    layered,
                    (value) => setModal(() => layered = value),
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
              label: l.rpStageCreation,
              tone: StudioDialogBtnTone.primary,
              onPressed: nameCtrl.text.trim().isEmpty
                  ? null
                  : () {
                      final name = nameCtrl.text.trim();
                      final rawId = idCtrl.text.trim();
                      final baseId = rawId.isNotEmpty
                          ? _slugify(rawId, kind.name)
                          : _slugify(name, kind.name);
                      final existingIds = {
                        for (final e in widget.story.stageEntities) e.id,
                        if (rawId.isEmpty)
                          for (final e
                              in widget.story.resolveEffectiveStageEntities(
                                widget.personas,
                                lorebookGroups: widget.lorebookGroups,
                              ))
                            e.id,
                      };
                      var id = baseId;
                      var suffix = 2;
                      while (existingIds.contains(id)) {
                        id = '${baseId}_$suffix';
                        suffix++;
                      }
                      Navigator.pop(
                        ctx,
                        TextStageEntity(
                          id: id,
                          name: name,
                          kind: kind,
                          layered:
                              kind == TextStageEntityKind.person && layered,

                          defaultScale: kind == TextStageEntityKind.giant
                              ? 1.45
                              : 1,
                        ),
                      );
                    },
            ),
          ],
        ),
      ),
    );
    disposeAfterStudioDialog([
      nameCtrl,
      idCtrl,
    ], reduceAnimations: reduceAnimations);

    if (created != null && mounted) {
      setState(
        () => _tab = created.kind == TextStageEntityKind.person
            ? _VisualPanelTab.persons
            : _VisualPanelTab.props,
      );
      widget.actions.onUpsertStageEntity?.call(created);
      await _openEntityEditorDialog(created);
    }
  }

  Widget _layerMode(bool layered, ValueChanged<bool> select) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        UiSegmented<bool>(
          values: const [false, true],
          selected: layered,
          expand: true,
          itemPadding: 5,
          labelOf: (value) => value ? l.rpStageBind : l.roleFlats,
          onChanged: select,
        ),
        if (layered)
          Text(
            l.rpStageBindHint,
            style: UiText.sans(11.5, color: context.ui.muted),
          ),
      ],
    );
  }

  Widget _preview(TextStageEntity entity) {
    final files = entity.resolveRenderFiles();
    final body = files.bodyFile == null
        ? null
        : widget.imageResolver?.call(widget.story.id, files.bodyFile!);
    if (body == null) return const SizedBox.shrink();
    final head = files.headFile == null
        ? null
        : widget.imageResolver?.call(widget.story.id, files.headFile!);
    final person = entity.kind == TextStageEntityKind.person;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        height: 190,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const TextStageCheckerboard(),
            Align(
              alignment: person ? Alignment.bottomCenter : Alignment.center,
              child: SizedBox(
                width: 186,
                height: person ? 176 : 152,
                child: StagePortraitPreview(
                  entity: entity,
                  body: body,
                  head: head,
                ),
              ),
            ),
            if (person)
              Positioned(
                right: 10,
                bottom: 10,
                child: Container(
                  width: 72,
                  height: 84,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: context.ui.raised,
                    border: Border.all(color: context.ui.line),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: StagePortraitPreview(
                    entity: entity,
                    body: body,
                    head: head,
                    bust: true,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openEntityEditorDialog(TextStageEntity initial) async {
    final c = context.ui;
    final l = context.l10n;
    final reduceAnimations = studioDialogReduceAnimations(context);
    var draft = initial;
    final nameCtrl = TextEditingController(text: initial.name);

    await showStudioDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          void commit(TextStageEntity next) {
            draft = next;
            widget.actions.onUpsertStageEntity?.call(next);
            setModal(() {});
          }

          Future<void> addVariant() async {
            final meta = await _promptAssetMeta(
              title: draft.layered ? l.roleAddFace : l.roleAddArt,
              idHint: draft.kind == TextStageEntityKind.person
                  ? 'calm / smirk / shock'
                  : 'active / overload',
            );
            if (meta == null || !ctx.mounted) return;
            final importCb = widget.actions.onImportStageEntityVariant;
            if (importCb == null) return;
            final fileName = await importCb(
              draft.id,
              suggestedSlug: '${draft.id}_${meta.id}',
              layered: draft.layered,
            );
            if (fileName == null || fileName.isEmpty || !ctx.mounted) return;
            final nextVariant = TextStageSpriteVariant(
              id: meta.id,
              label: meta.label,
              note: meta.note,
              fileName: fileName,
            );
            final list = [
              for (final v in draft.variants)
                if (v.id != nextVariant.id) v,
              nextVariant,
            ];
            commit(
              draft.copyWith(
                variants: List.unmodifiable(list),
                defaultExprId: draft.defaultExprId.isEmpty
                    ? nextVariant.id
                    : draft.defaultExprId,
              ),
            );
          }

          Future<void> addPose() async {
            final meta = await _promptAssetMeta(
              title: l.roleAddPose,
              idHint: 'default / coat / action',
            );
            if (meta == null || !ctx.mounted) return;
            final importCb = widget.actions.onImportStageEntityPose;
            if (importCb == null) return;
            final fileName = await importCb(
              draft.id,
              suggestedSlug: '${draft.id}_pose_${meta.id}',
            );
            if (fileName == null || fileName.isEmpty || !ctx.mounted) return;
            final nextPose = TextStagePoseLayer(
              id: meta.id,
              label: meta.label,
              note: meta.note,
              bodyFileName: fileName,
            );
            final list = [
              for (final p in draft.poses)
                if (p.id != nextPose.id) p,
              nextPose,
            ];
            commit(
              draft.copyWith(
                poses: List.unmodifiable(list),
                defaultPoseId: draft.defaultPoseId.isEmpty
                    ? nextPose.id
                    : draft.defaultPoseId,
              ),
            );
          }

          Widget assets({required bool poses}) {
            final items = poses
                ? [
                    for (final pose in draft.poses)
                      (
                        id: pose.id,
                        name: pose.displayLabel,
                        note: pose.note,
                        path: pose.bodyFileName,
                      ),
                  ]
                : [
                    for (final v in draft.variants)
                      (
                        id: v.id,
                        name: v.displayLabel,
                        note: v.note,
                        path: v.fileName,
                      ),
                  ];
            final selected = poses ? draft.defaultPoseId : draft.defaultExprId;

            Future<void> remove(String id, String name) async {
              if (!await confirmStageRemoval(ctx, name) || !ctx.mounted) return;
              if (poses) {
                final list = draft.poses
                    .where((p) => p.id != id)
                    .toList(growable: false);
                commit(
                  draft.copyWith(
                    poses: list,
                    defaultPoseId: selected == id
                        ? list.firstOrNull?.id ?? ''
                        : selected,
                  ),
                );
              } else {
                final list = draft.variants
                    .where((v) => v.id != id)
                    .toList(growable: false);
                commit(
                  draft.copyWith(
                    variants: list,
                    defaultExprId: selected == id
                        ? list.firstOrNull?.id ?? ''
                        : selected,
                  ),
                );
              }
            }

            void select(String id) {
              commit(
                poses
                    ? draft.copyWith(defaultPoseId: id)
                    : draft.copyWith(defaultExprId: id),
              );
              widget.actions.onPreviewStageVisual?.call(
                TextStageCueOp(
                  opIndex: -1,
                  id: draft.id,
                  slot: draft.defaultSlot,
                  pose: poses ? id : null,
                  expr: poses ? null : id,
                ),
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      poses
                          ? l.rolePose
                          : draft.layered
                          ? l.roleFace
                          : l.roleArt,
                      style: UiText.sans(
                        12,
                        color: c.ink,
                        weight: FontWeight.w600,
                      ),
                    ),
                    UiBtn(
                      size: UiBtnSize.small,
                      onTap: poses ? addPose : addVariant,
                      children: [
                        const UiGlyph(UiGlyphs.plus, size: 13),
                        Text(
                          poses
                              ? l.roleAddPose
                              : draft.layered
                              ? l.roleAddFace
                              : l.roleAddArt,
                        ),
                      ],
                    ),
                  ],
                ),
                for (final item in items)
                  RpAssetLine(
                    leading: _thumb(item.path),
                    title: item.name,
                    active: item.id == selected,
                    detail: item.note.isEmpty ? item.id : item.note,
                    onTap: () => select(item.id),
                    actions: [
                      if (item.id == selected)
                        UiGlyph(UiGlyphs.check, size: 14, color: c.goldInk),
                      UiIconBox(
                        glyph: UiGlyphs.trash,
                        tooltip: l.common_delete,
                        onTap: () => remove(item.id, item.name),
                      ),
                    ],
                  ),
              ],
            );
          }

          return StudioDialogFrame(
            width: 568,
            title: draft.name,
            subtitle: '${l.roleStageId} · ${draft.id}',
            body: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  if (draft.hasAnyAssets) _preview(draft),
                  StudioField(
                    label: l.rpStageLabel,
                    child: StudioTextField(controller: nameCtrl),
                  ),
                  StageFraming(
                    entity: draft,
                    update: (fn) => commit(fn(draft)),
                  ),
                  Divider(height: 1, color: c.border),
                  if (draft.kind == TextStageEntityKind.person)
                    _layerMode(
                      draft.layered,
                      (on) => commit(draft.copyWith(layered: on)),
                    ),
                  if (draft.layered) assets(poses: true),
                  assets(poses: false),
                ],
              ),
            ),
            actions: [
              if (draft.hasAnyAssets &&
                  widget.actions.onPreviewStageVisual != null)
                StudioDialogBtn(
                  glyph: UiGlyphs.eye,
                  label: l.rpStageShow,
                  onPressed: () => widget.actions.onPreviewStageVisual?.call(
                    TextStageCueOp(
                      opIndex: -1,
                      id: draft.id,
                      pose: draft.defaultPoseId.isEmpty
                          ? null
                          : draft.defaultPoseId,
                      expr: draft.defaultExprId.isEmpty
                          ? null
                          : draft.defaultExprId,
                      slot: draft.defaultSlot,
                      scale: draft.defaultScale,
                      flip: draft.defaultFlip,
                    ),
                  ),
                ),
              StudioDialogBtn(
                label: l.wlReady,
                tone: StudioDialogBtnTone.primary,
                onPressed: () {
                  final nextName = nameCtrl.text.trim();
                  if (nextName.isNotEmpty && nextName != draft.name) {
                    commit(draft.copyWith(name: nextName));
                  }
                  Navigator.pop(ctx);
                },
              ),
            ],
          );
        },
      ),
    );
    disposeAfterStudioDialog([nameCtrl], reduceAnimations: reduceAnimations);
  }

  Future<({String id, String label, String note})?> _promptAssetMeta({
    required String title,
    required String idHint,
  }) async {
    final l = context.l10n;
    final reduceAnimations = studioDialogReduceAnimations(context);
    final idCtrl = TextEditingController();
    final labelCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final res =
        await showStudioDialog<({String id, String label, String note})>(
          context: context,
          builder: (ctx) => StudioDialogFrame(
            width: 410,
            title: title,
            body: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  StudioField(
                    label: l.rpStageAssetId,

                    child: StudioTextField(
                      controller: idCtrl,
                      autofocus: true,
                      mono: true,
                      hint: idHint,
                    ),
                  ),
                  StudioField(
                    label: l.roleLabel,
                    trailing: l.tools_optional,
                    child: StudioTextField(controller: labelCtrl),
                  ),
                  StudioField(
                    label: l.rpStageAssetNote,
                    trailing: l.tools_optional,
                    child: StudioTextField(
                      controller: noteCtrl,
                      hint: l.roleWhenHint,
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
                label: l.rpStageImportImage,
                tone: StudioDialogBtnTone.primary,
                onPressed: () {
                  final raw = idCtrl.text.trim();
                  final label = labelCtrl.text.trim();
                  final id = raw.isNotEmpty
                      ? _slugify(raw, 'state')
                      : _slugify(label, 'state');
                  Navigator.pop(ctx, (
                    id: id,
                    label: label,
                    note: noteCtrl.text.trim(),
                  ));
                },
              ),
            ],
          ),
        );
    disposeAfterStudioDialog([
      idCtrl,
      labelCtrl,
      noteCtrl,
    ], reduceAnimations: reduceAnimations);
    return res;
  }

  Future<void> _editBackdropNote(TextStageBackdropAsset bg) async {
    final l = context.l10n;
    final reduceAnimations = studioDialogReduceAnimations(context);
    final nameCtrl = TextEditingController(text: bg.name);
    final noteCtrl = TextEditingController(text: bg.note);
    final saved = await showStudioDialog<TextStageBackdropAsset>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        width: 410,
        title: l.rpStageSets,
        subtitle: bg.id,
        body: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              StudioField(
                label: l.rpStageSceneName,
                child: StudioTextField(controller: nameCtrl, autofocus: true),
              ),
              StudioField(
                label: l.rpStageMood,
                trailing: l.tools_optional,
                child: StudioTextField(
                  controller: noteCtrl,
                  minLines: 2,
                  maxLines: 3,
                  hint: l.rpStageMoodHint,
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
              bg.copyWith(
                name: nameCtrl.text.trim().isEmpty
                    ? bg.name
                    : nameCtrl.text.trim(),
                note: noteCtrl.text.trim(),
              ),
            ),
          ),
        ],
      ),
    );
    disposeAfterStudioDialog([
      nameCtrl,
      noteCtrl,
    ], reduceAnimations: reduceAnimations);
    if (saved != null) {
      widget.actions.onUpdateStageBackdrop?.call(saved);
    }
  }

  Widget _buildLiveFxPreviewSection(
    BuildContext context, {
    required List<TextStageEntityPlacement> placements,
    required List<TextStageEntity> effectiveEntities,
  }) {
    final c = context.ui;
    final entityMap = {for (final e in effectiveEntities) e.id: e};
    final visible = placements
        .where((p) => entityMap.containsKey(p.entityId))
        .toList(growable: false);
    if (visible.isEmpty || widget.actions.onPreviewStageVisual == null) {
      return const SizedBox.shrink();
    }

    final target = visible.firstWhere(
      (p) => p.entityId == _selectedLiveEntityId,
      orElse: () {
        final speaking = visible.where((p) => p.speaking).toList();
        if (speaking.isNotEmpty) {
          speaking.sort((a, b) => b.orderSeq.compareTo(a.orderSeq));
          return speaking.first;
        }
        final sorted = List<TextStageEntityPlacement>.of(visible)
          ..sort((a, b) => b.orderSeq.compareTo(a.orderSeq));
        return sorted.first;
      },
    );

    final l = context.l10n;
    void cue({TextStageSpriteStyle? style, TextStageSpriteFx? fx}) =>
        widget.actions.onPreviewStageVisual?.call(
          TextStageCueOp(
            opIndex: -1,
            id: target.entityId,
            style: style,
            fx: fx,
          ),
        );
    String title(TextStageEntityPlacement p) => entityMap[p.entityId]!.name;

    return Column(
      key: const Key('text-studio-visual-live-fx-card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          spacing: 5,
          children: [
            Text(l.rpStageLiveFx, style: UiText.sans(11.5, color: c.muted)),
            Expanded(
              child: visible.length == 1
                  ? Text(
                      title(target),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        11.5,
                        color: c.goldInk,
                        weight: FontWeight.w600,
                      ),
                    )
                  : RpSelector(
                      label: l.rpStageTarget,
                      options: visible,
                      current: target,
                      name: title,
                      select: (p) =>
                          setState(() => _selectedLiveEntityId = p.entityId),
                    ),
            ),
            if (target.style == TextStageSpriteStyle.silhouette)
              UiBtn(
                key: const Key('text-studio-visual-reveal-btn'),
                size: UiBtnSize.small,
                tone: UiBtnTone.solid,
                onTap: () => cue(style: TextStageSpriteStyle.none),
                children: [Text(l.rpStageReveal)],
              ),
          ],
        ),
        Semantics(
          label: l.rpStageLook,
          child: Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final st in TextStageSpriteStyle.values)
                UiFilterChip(
                  key: Key('text-studio-visual-style-${st.wireName}'),
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  label: switch (st) {
                    TextStageSpriteStyle.none => l.rpStyleNatural,
                    TextStageSpriteStyle.silhouette => l.rpStyleSilhouette,
                    TextStageSpriteStyle.comms => l.rpStyleComms,
                    TextStageSpriteStyle.glitch => l.rpStyleGlitch,
                    TextStageSpriteStyle.memory => l.rpStyleMemory,
                    TextStageSpriteStyle.backlight => l.rpStyleLight,
                  },
                  selected: target.style == st,
                  onTap: () => cue(style: st),
                ),
            ],
          ),
        ),
        Semantics(
          label: l.rpStageEffect,
          child: LayoutBuilder(
            builder: (context, box) {
              final columns =
                  MediaQuery.textScalerOf(context).scale(12) > 14 ||
                      box.maxWidth < 240 ||
                      l.localeName.startsWith('en')
                  ? 2
                  : 4;
              return Wrap(
                spacing: 4,
                runSpacing: 2,
                children: [
                  for (final (fx, label) in [
                    (TextStageSpriteFx.recoil, l.rpFxRecoil),
                    (TextStageSpriteFx.nod, l.rpFxNod),
                    (TextStageSpriteFx.tense, l.rpFxTense),
                    (TextStageSpriteFx.loom, l.rpFxLoom),
                    (TextStageSpriteFx.hit, l.rpFxHit),
                    (TextStageSpriteFx.startle, l.rpFxStartle),
                    (TextStageSpriteFx.flashIn, l.rpFxFlash),
                    (TextStageSpriteFx.dissolve, l.rpFxVanish),
                  ])
                    SizedBox(
                      width: (box.maxWidth + 4) / columns - 4,
                      child: UiBtn(
                        expand: true,
                        key: Key('text-studio-visual-fx-${fx.wireName}'),
                        tone: UiBtnTone.ghost,
                        size: UiBtnSize.small,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        onTap: () => cue(fx: fx),
                        children: [
                          Flexible(
                            child: Text(label, overflow: TextOverflow.ellipsis),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        Divider(height: 1, color: c.border),
      ],
    );
  }

  Widget _thumb(String? file, {bool background = false}) {
    final c = context.ui;
    final image = file == null
        ? null
        : widget.imageResolver?.call(widget.story.id, file);
    final empty = Center(
      child: UiGlyph(
        background ? UiGlyphs.landscape : UiGlyphs.picture,
        size: 15,
        color: c.muted,
      ),
    );
    return Container(
      height: background ? 38 : 40,
      width: background ? 58 : 34,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(5),
      ),
      child: image == null
          ? empty
          : Image(
              image: image,
              fit: background ? BoxFit.cover : BoxFit.contain,
              errorBuilder: (_, _, _) => empty,
            ),
    );
  }

  Widget _performer(TextStageEntity? sprite, {TextPersona? linked}) {
    final l = context.l10n;
    final a = widget.actions;
    final placement = widget.liveSnapshot.placements
        .where((p) => p.entityId == sprite?.id)
        .firstOrNull;
    final files = sprite?.resolveRenderFiles();
    final slot = sprite?.defaultSlot;
    final detail = [
      if (linked != null && linked.id == widget.story.personaId) l.roleLead,
      if (sprite == null)
        l.rpCastPlain
      else if (!sprite.hasAnyAssets)
        l.rpStageEmptyArt
      else ...[
        if (placement != null) l.rpStageLive,
        if (placement == null && slot != null)
          '${l.common_default} · ${roleSlotName(context, slot)}',
        if (placement == null)
          sprite.layered
              ? l.roleStacked(sprite.poses.length, sprite.variants.length)
              : l.roleFlatCount(sprite.variants.length),
      ],
    ].join(' · ');
    void edit() {
      if (linked != null) {
        a.onOpenCharacterLibrary?.call(linked.id);
      } else {
        _openEntityEditorDialog(sprite!);
      }
    }

    final active = placement != null;
    return RpAssetLine(
      leading: linked != null
          ? TextPersonaAvatar(
              persona: linked,
              imageResolver: widget.imageResolver,
              size: 34,
              radius: 6,
            )
          : _thumb(files?.bodyFile ?? files?.headFile),
      title: linked?.name ?? sprite!.name,
      detail: detail,
      active: active,
      onTap: edit,
      actions: [
        if (sprite != null &&
            (sprite.hasAnyAssets || active) &&
            a.onPreviewStageVisual != null)
          UiIconBox(
            key: Key('rp-cue-${linked?.id ?? sprite.id}'),
            glyph: active ? UiGlyphs.eyeOff : UiGlyphs.play,
            tooltip: active ? l.rpStageOut : l.rpStageShow,
            color: active ? context.ui.goldInk : null,
            onTap: () => a.onPreviewStageVisual?.call(
              active
                  ? TextStageCueOp(opIndex: -1, id: sprite.id, isLeave: true)
                  : TextStageCueOp(
                      opIndex: -1,
                      id: sprite.id,
                      slot: sprite.defaultSlot,
                      scale: sprite.defaultScale,
                      flip: sprite.defaultFlip,
                    ),
            ),
          ),
        if (linked != null && a.onOpenCharacterLibrary != null)
          UiIconBox(
            glyph: UiGlyphs.external,
            tooltip: l.common_edit,
            onTap: edit,
          ),
      ],
      more: linked != null
          ? const []
          : [
              UiMenuItem(
                glyph: UiGlyphs.pencil,
                label: l.rpStageEdit,
                onTap: edit,
              ),
              if (a.onDeleteStageEntity != null)
                UiMenuItem(
                  danger: true,
                  glyph: UiGlyphs.trash,
                  label: l.common_delete,
                  onTap: () async {
                    if (await confirmStageRemoval(context, sprite!.name) &&
                        mounted) {
                      a.onDeleteStageEntity!(sprite.id);
                    }
                  },
                ),
            ],
    );
  }

  Widget _backdrop(TextStageBackdropAsset bg) {
    final l = context.l10n;
    final live = widget.liveSnapshot;
    final a = widget.actions;
    final active = live.bgId == bg.id;
    final blurred = active && live.bgBlur;
    final scoped = TextWorldAssetRef.isScopedRef(bg.fileName);
    void apply(TextStageBgTransition transition) =>
        a.onPreviewStageVisual?.call(
          TextStageBgOp(
            opIndex: -1,
            id: bg.id,
            transition: transition,
            blur: false,
          ),
        );
    void manage() {
      if (!scoped) {
        _editBackdropNote(bg);
        return;
      }
      final world = TextWorldAssetRef.parseWorldRef(bg.fileName);
      a.onOpenCodexSection?.call(
        world != null
            ? 'group:${world.groupId}:backdrops'
            : TextWorldAssetRef.parseGeneralRef(bg.fileName) != null
            ? 'general:backdrops'
            : 'story:${widget.story.id}:backdrops',
      );
    }

    return RpAssetLine(
      key: Key('rp-bg-${bg.id}'),
      leading: _thumb(bg.fileName, background: true),
      title: bg.name,
      detail: [
        if (active) l.rpStageLive,
        if (blurred) l.rpStageBlur,
        if (bg.note.isNotEmpty) bg.note,
      ].join(' · '),
      active: active,
      onTap: () => apply(TextStageBgTransition.fade),
      actions: [
        if (active)
          UiIconBox(
            key: const Key('rp-bg-hide'),
            glyph: UiGlyphs.eyeOff,
            tooltip: l.rpStageHide,
            color: context.ui.goldInk,
            onTap: () => a.onPreviewStageVisual?.call(
              const TextStageBgOp(
                opIndex: -1,
                id: 'none',
                transition: TextStageBgTransition.fade,
              ),
            ),
          )
        else
          UiIconBox(
            glyph: UiGlyphs.play,
            tooltip: l.rpStageFade,
            onTap: () => apply(TextStageBgTransition.fade),
          ),
      ],
      more: [
        UiMenuItem(
          glyph: UiGlyphs.landscape,
          label: l.rpStageFade,
          onTap: () => apply(TextStageBgTransition.fade),
        ),
        UiMenuItem(
          glyph: UiGlyphs.square,
          label: l.rpStageBlack,
          onTap: () => apply(TextStageBgTransition.black),
        ),
        UiMenuItem(
          glyph: UiGlyphs.layers,
          label: blurred ? l.rpStageSharp : l.rpStageBlur,
          onTap: () => a.onPreviewStageVisual?.call(
            TextStageBgOp(opIndex: -1, id: bg.id, blur: !blurred),
          ),
        ),
        UiMenuItem(
          divider: true,
          glyph: scoped ? UiGlyphs.external : UiGlyphs.pencil,
          label: scoped ? l.rpStageGallery : l.common_edit,
          onTap: manage,
        ),
        if (!scoped && a.onDeleteStageBackdrop != null)
          UiMenuItem(
            danger: true,
            glyph: UiGlyphs.trash,
            label: l.common_delete,
            onTap: () async {
              if (await confirmStageRemoval(context, bg.name) && mounted) {
                a.onDeleteStageBackdrop!(bg.id);
              }
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final entities = widget.story.stageEntities;
    final effectiveEntities = widget.story.resolveEffectiveStageEntities(
      widget.personas,
      lorebookGroups: widget.lorebookGroups,
    );
    final backdrops = widget.effectiveBackdrops ?? widget.story.stageBackdrops;
    final totalEntities = effectiveEntities.length;
    final totalBgs = backdrops.length;
    final live = widget.liveSnapshot;

    final boundProtag =
        widget.story.personaId != null && widget.story.personaId!.isNotEmpty
        ? widget.personas
              .where((p) => p.id == widget.story.personaId)
              .firstOrNull
        : null;
    final mountedCast = widget.story.resolveMountedCast(
      widget.personas,
      lorebookGroups: widget.lorebookGroups,
    );
    final linkedLibraryItems = <TextPersona>[
      if (boundProtag != null) boundProtag,
      ...mountedCast,
    ];
    final mountableCandidates = widget.personas
        .where((p) => p.id != widget.story.personaId)
        .toList(growable: false);

    final persons = entities
        .where((e) => e.kind == TextStageEntityKind.person)
        .toList(growable: false);
    final propsAndGiants = entities
        .where((e) => e.kind != TextStageEntityKind.person)
        .toList(growable: false);

    final l = context.l10n;
    final a = widget.actions;
    final isCast = _tab == _VisualPanelTab.persons;
    return RpSection(
      key: const Key('text-studio-visual-stage-params-card'),
      title: l.rpStageTitle,
      summary: l.rpStageContents(totalEntities, totalBgs),
      open: _expanded,
      toggle: () => setState(() => _expanded = !_expanded),
      actions: [
        if (a.onOpenCodexSection != null)
          UiIconBox(
            key: const Key('text-studio-visual-open-codex-btn'),
            glyph: UiGlyphs.picture,
            tooltip: l.rpStageGallery,
            onTap: () =>
                a.onOpenCodexSection!('story:${widget.story.id}:backdrops'),
          ),
        if (live.isNotEmpty && a.onClearStageVisual != null)
          UiIconBox(
            key: const Key('rp-clear-stage'),
            glyph:
                'M15 9l6-6m-9 4l5 5-3 4-6-6zM8 10c-1 4-3 6-6 7 3 3 8 4 13 3l-1-4M6 19l3-3',
            tooltip: l.rpStageClear,
            onTap: a.onClearStageVisual,
          ),
      ],
      children: [
        if (live.placements.isNotEmpty)
          _buildLiveFxPreviewSection(
            context,
            placements: live.placements,
            effectiveEntities: effectiveEntities,
          ),
        if (widget.story.isThirdPartyEngine &&
            (linkedLibraryItems.isNotEmpty ||
                a.onOpenCharacterLibrary != null ||
                mountableCandidates.isNotEmpty)) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  l.rpStageAssets,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(11.5, color: c.muted),
                ),
              ),
              if (a.onOpenCharacterLibrary != null)
                UiBtn(
                  size: UiBtnSize.small,
                  tone: UiBtnTone.ghost,
                  onTap: () => a.onOpenCharacterLibrary!(null),
                  children: [
                    Text(l.rpCastManage),
                    const UiGlyph(UiGlyphs.external, size: 11),
                  ],
                ),
              if (mountableCandidates.isNotEmpty &&
                  a.onToggleStoryMountedPersona != null)
                UiAnchoredMenu(
                  right: true,
                  items: [
                    for (final item in mountableCandidates)
                      UiMenuItem(
                        label: item.name,
                        leading: TextPersonaAvatar(
                          persona: item,
                          imageResolver: widget.imageResolver,
                          size: 23,
                          radius: 5,
                        ),
                        subtitle: item.hasStageAssets
                            ? l.roleArt
                            : l.rpCastPlain,
                        checked: widget.story.mountedPersonaIds.contains(
                          item.id,
                        ),
                        onTap: () => a.onToggleStoryMountedPersona!(
                          widget.story.id,
                          item.id,
                        ),
                      ),
                  ],
                  trigger: (open) => UiIconBox(
                    glyph: UiGlyphs.userPlus,
                    tooltip: l.rpStageCastFrom,
                    onTap: open,
                  ),
                ),
            ],
          ),
          for (final item in linkedLibraryItems)
            _performer(item.toEffectiveStageEntity(), linked: item),
        ],
        UiSegmented<_VisualPanelTab>(
          key: const Key('rp-stage-tabs'),
          values: _VisualPanelTab.values,
          selected: _tab,
          expand: true,
          height: 30,
          itemPadding: 4,
          labelOf: (tab) => switch (tab) {
            _VisualPanelTab.persons => l.roleCast,
            _VisualPanelTab.props => l.rpStageProps,
            _VisualPanelTab.backdrops => l.rpStageSets,
          },
          onChanged: (tab) => setState(() => _tab = tab),
        ),
        if (_tab == _VisualPanelTab.backdrops) ...[
          for (final bg in backdrops) _backdrop(bg),
          if (a.onImportStageBackdrop != null)
            UiBtn(
              key: const Key('rp-stage-import'),
              size: UiBtnSize.small,
              tone: UiBtnTone.ghost,
              expand: true,
              onTap: () => a.onImportStageBackdrop!(),
              children: [
                const UiGlyph(UiGlyphs.plus, size: 13),
                Text(l.rpStageImport),
              ],
            ),
        ] else ...[
          for (final entity in isCast ? persons : propsAndGiants)
            _performer(entity),
          if (a.onUpsertStageEntity != null)
            UiBtn(
              key: const Key('rp-stage-add'),
              size: UiBtnSize.small,
              tone: UiBtnTone.ghost,
              expand: true,
              onTap: () => _openCreateEntityDialog(
                initialKind: isCast
                    ? TextStageEntityKind.person
                    : TextStageEntityKind.prop,
              ),
              children: [
                const UiGlyph(UiGlyphs.plus, size: 13),
                Flexible(
                  child: Text(isCast ? l.rpStageNewPerson : l.rpStageNewProp),
                ),
              ],
            ),
        ],
      ],
    );
  }
}
