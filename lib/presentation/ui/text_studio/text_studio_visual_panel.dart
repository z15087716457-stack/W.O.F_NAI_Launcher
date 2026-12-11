import 'package:flutter/material.dart';

import '../../../data/models/text_studio/text_narrative_stage_parser.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_colors.dart';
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

  @override
  void initState() {
    super.initState();
    _expanded = widget.story.hasAnyVisualStageAssets(widget.personas);
  }

  @override
  void didUpdateWidget(covariant TextStudioVisualPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.story.id != widget.story.id) {
      _expanded = widget.story.hasAnyVisualStageAssets(widget.personas);
      _selectedLiveEntityId = null;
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
    final c = context.ui;
    final nameCtrl = TextEditingController();
    final idCtrl = TextEditingController();
    var kind = initialKind;
    var layered = false;
    TextStageSlot? slot;
    var scale = initialKind == TextStageEntityKind.giant ? 1.45 : 1.0;
    var flip = false;

    final created = await showDialog<TextStageEntity>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          backgroundColor: c.raised,
          title: Text(
            initialKind == TextStageEntityKind.person
                ? '新建角色立绘'
                : '新建道具 / 实体',
            style: UiText.sans(14, weight: FontWeight.w600, color: c.ink),
          ),
          content: SizedBox(
            width: 390,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    style: UiText.sans(12.5, color: c.ink),
                    decoration: InputDecoration(
                      labelText: '实体名称（如 阿柊 / 旧无线电 / 场景物件）',
                      labelStyle: UiText.sans(11.5, color: c.muted),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                  ),
                  TextField(
                    controller: idCtrl,
                    style: UiText.mono(12, color: c.ink),
                    decoration: InputDecoration(
                      labelText: '调用 ID（留空自动生成，GM 通过 id 调用）',
                      labelStyle: UiText.sans(11.5, color: c.muted),
                      hintText: 'ahiu / radio / titan',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                  ),
                  Row(
                    spacing: 8,
                    children: [
                      Text('类型', style: UiText.sans(11.5, color: c.muted)),
                      for (final k in TextStageEntityKind.values)
                        ChoiceChip(
                          label: Text(
                            k.labelZh,
                            style: UiText.sans(11, color: c.ink),
                          ),
                          selected: kind == k,
                          onSelected: (_) => setModal(() {
                            kind = k;
                            if (k == TextStageEntityKind.giant) {
                              scale = 1.45;
                              layered = false;
                            } else if (k == TextStageEntityKind.prop) {
                              scale = 1.0;
                              layered = false;
                            } else {
                              scale = 1.0;
                            }
                          }),
                        ),
                    ],
                  ),
                  if (kind == TextStageEntityKind.person)
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Galgame 身体 + 头部表情分层结构',
                        style: UiText.sans(12, color: c.ink),
                      ),
                      subtitle: Text(
                        '开启后可分别上传同画布身体图与透明头部表情图，自由组合换装与表情。',
                        style: UiText.sans(10.5, color: c.muted),
                      ),
                      value: layered,
                      onChanged: (v) => setModal(() => layered = v),
                    ),
                  _SlotPickerRow(
                    value: slot,
                    onChanged: (s) => setModal(() => slot = s),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '默认水平镜像朝向（flip）',
                      style: UiText.sans(12, color: c.ink),
                    ),
                    subtitle: Text(
                      '适合侧面立绘互相对峙；演出中 GM 也可随时通过 flip 动态转向。',
                      style: UiText.sans(10.5, color: c.muted),
                    ),
                    value: flip,
                    onChanged: (v) => setModal(() => flip = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                final rawId = idCtrl.text.trim();
                final baseId = rawId.isNotEmpty
                    ? _slugify(rawId, kind.name)
                    : _slugify(name, kind.name);
                final existingIds = {
                  for (final e in widget.story.stageEntities) e.id,
                  if (rawId.isEmpty)
                    for (final e in widget.story.resolveEffectiveStageEntities(
                      widget.personas,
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
                    layered: kind == TextStageEntityKind.person && layered,
                    defaultSlot: slot,
                    defaultScale: scale,
                    defaultFlip: flip,
                  ),
                );
              },
              child: const Text('创建并配置图片'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    idCtrl.dispose();

    if (created != null && mounted) {
      widget.actions.onUpsertStageEntity?.call(created);
      await _openEntityEditorDialog(created);
    }
  }

  Future<void> _openEntityEditorDialog(TextStageEntity initial) async {
    final c = context.ui;
    var draft = initial;
    final nameCtrl = TextEditingController(text: initial.name);

    await showDialog<void>(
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
              title: draft.layered ? '添加头部表情层 PNG' : '添加立绘 / 状态 PNG',
              idHint: draft.kind == TextStageEntityKind.person
                  ? 'calm / smirk / shock'
                  : 'active / overload',
              noteHint: '给 GM 的简短触发提示（如「惊愕后仰」「红灯过载」）',
            );
            if (meta == null) return;
            final importCb = widget.actions.onImportStageEntityVariant;
            if (importCb == null) return;
            final fileName = await importCb(
              draft.id,
              suggestedSlug: '${draft.id}_${meta.id}',
              layered: draft.layered,
            );
            if (fileName == null || fileName.isEmpty) return;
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
              title: '添加身体 / 服装姿态层 PNG',
              idHint: 'default / coat / action',
              noteHint: '给 GM 的姿态备注（如「常服站姿」「扶耳麦警觉」）',
            );
            if (meta == null) return;
            final importCb = widget.actions.onImportStageEntityPose;
            if (importCb == null) return;
            final fileName = await importCb(
              draft.id,
              suggestedSlug: '${draft.id}_pose_${meta.id}',
            );
            if (fileName == null || fileName.isEmpty) return;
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

          return AlertDialog(
            backgroundColor: c.raised,
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    '配置实体 · ${draft.name} (${draft.id})',
                    style: UiText.sans(14, weight: FontWeight.w600, color: c.ink),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton.icon(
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
                  icon: const Icon(Icons.visibility_outlined, size: 14),
                  label: const Text('试演上台'),
                ),
              ],
            ),
            content: SizedBox(
              width: 470,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      style: UiText.sans(12.5, color: c.ink),
                      decoration: InputDecoration(
                        labelText: '显示名',
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(7),
                        ),
                      ),
                      onChanged: (v) {
                        final trimmed = v.trim();
                        if (trimmed.isNotEmpty && trimmed != draft.name) {
                          commit(draft.copyWith(name: trimmed));
                        }
                      },
                    ),
                    _SlotPickerRow(
                      value: draft.defaultSlot,
                      onChanged: (s) => commit(
                        s == null
                            ? draft.copyWith(clearDefaultSlot: true)
                            : draft.copyWith(defaultSlot: s),
                      ),
                    ),
                    Row(
                      children: [
                        Text(
                          '默认缩放 ${draft.defaultScale.toStringAsFixed(2)}x',
                          style: UiText.sans(11.5, color: c.muted),
                        ),
                        Expanded(
                          child: Slider(
                            value: draft.defaultScale.clamp(0.5, 2.0),
                            min: 0.5,
                            max: 2.0,
                            divisions: 30,
                            onChanged: (v) =>
                                commit(draft.copyWith(defaultScale: v)),
                          ),
                        ),
                      ],
                    ),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '默认水平镜像（flip）',
                        style: UiText.sans(12, color: c.ink),
                      ),
                      value: draft.defaultFlip,
                      onChanged: (v) => commit(draft.copyWith(defaultFlip: v)),
                    ),
                    if (draft.kind == TextStageEntityKind.person) ...[
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '分层立绘模式（身体 + 头部表情叠加）',
                          style: UiText.sans(12, color: c.ink),
                        ),
                        value: draft.layered,
                        onChanged: (v) => commit(draft.copyWith(layered: v)),
                      ),
                      Row(
                        children: [
                          Text(
                            '胸像焦点 Y ${(draft.focusY * 100).round()}%',
                            style: UiText.sans(11, color: c.muted),
                          ),
                          Expanded(
                            child: Slider(
                              value: draft.focusY.clamp(0.0, 0.8),
                              min: 0.0,
                              max: 0.8,
                              onChanged: (v) =>
                                  commit(draft.copyWith(focusY: v)),
                            ),
                          ),
                          Text(
                            '放大 ${draft.focusZoom.toStringAsFixed(1)}x',
                            style: UiText.sans(11, color: c.muted),
                          ),
                          SizedBox(
                            width: 100,
                            child: Slider(
                              value: draft.focusZoom.clamp(1.0, 2.6),
                              min: 1.0,
                              max: 2.6,
                              onChanged: (v) =>
                                  commit(draft.copyWith(focusZoom: v)),
                            ),
                          ),
                        ],
                      ),
                    ],

                    if (draft.layered) ...[
                      Row(
                        children: [
                          Text(
                            '身体 / 服装姿态层 (${draft.poses.length})',
                            style: UiText.sans(
                              12,
                              weight: FontWeight.w600,
                              color: c.ink,
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: addPose,
                            icon: const Icon(Icons.add_photo_alternate_outlined, size: 14),
                            label: const Text('导入身体 PNG'),
                          ),
                        ],
                      ),
                      if (draft.poses.isEmpty)
                        Text(
                          '尚未导入身体层 PNG（需与头部层同画布尺寸以保持 1:1 对齐）。',
                          style: UiText.sans(11, color: c.faint),
                        )
                      else
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final pose in draft.poses)
                              _AssetChip(
                                label: pose.displayLabel,
                                sub: pose.note,
                                imageProvider: widget.imageResolver?.call(
                                  widget.story.id,
                                  pose.bodyFileName,
                                ),
                                selected: draft.defaultPoseId == pose.id,
                                onTap: () {
                                  commit(draft.copyWith(defaultPoseId: pose.id));
                                  widget.actions.onPreviewStageVisual?.call(
                                    TextStageCueOp(
                                      opIndex: -1,
                                      id: draft.id,
                                      pose: pose.id,
                                      slot: draft.defaultSlot,
                                    ),
                                  );
                                },
                                onDelete: () => commit(
                                  draft.copyWith(
                                    poses: List.unmodifiable(
                                      draft.poses
                                          .where((p) => p.id != pose.id)
                                          .toList(),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                    ],

                    Row(
                      children: [
                        Text(
                          draft.layered
                              ? '头部表情覆盖层 (${draft.variants.length})'
                              : '差分 / 状态图 (${draft.variants.length})',
                          style: UiText.sans(
                            12,
                            weight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: addVariant,
                          icon: const Icon(Icons.add_photo_alternate_outlined, size: 14),
                          label: Text(draft.layered ? '导入头部 PNG' : '导入状态 PNG'),
                        ),
                      ],
                    ),
                    if (draft.variants.isEmpty)
                      Text(
                        '导入透明背景 PNG 后，GM 即可在正文流式演出中按状态 ID 自由调用。',
                        style: UiText.sans(11, color: c.faint),
                      )
                    else
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final v in draft.variants)
                            _AssetChip(
                              label: v.displayLabel,
                              sub: v.note,
                              imageProvider: widget.imageResolver?.call(
                                widget.story.id,
                                v.fileName,
                              ),
                              selected: draft.defaultExprId == v.id,
                              onTap: () {
                                commit(draft.copyWith(defaultExprId: v.id));
                                widget.actions.onPreviewStageVisual?.call(
                                  TextStageCueOp(
                                    opIndex: -1,
                                    id: draft.id,
                                    expr: v.id,
                                    slot: draft.defaultSlot,
                                  ),
                                );
                              },
                              onDelete: () => commit(
                                draft.copyWith(
                                  variants: List.unmodifiable(
                                    draft.variants
                                        .where((x) => x.id != v.id)
                                        .toList(),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  final nextName = nameCtrl.text.trim();
                  if (nextName.isNotEmpty && nextName != draft.name) {
                    commit(draft.copyWith(name: nextName));
                  }
                  Navigator.pop(ctx);
                },
                child: const Text('完成'),
              ),
            ],
          );
        },
      ),
    );
    nameCtrl.dispose();
  }

  Future<({String id, String label, String note})?> _promptAssetMeta({
    required String title,
    required String idHint,
    required String noteHint,
  }) async {
    final c = context.ui;
    final idCtrl = TextEditingController();
    final labelCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final res = await showDialog<({String id, String label, String note})>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.raised,
        title: Text(
          title,
          style: UiText.sans(13.5, weight: FontWeight.w600, color: c.ink),
        ),
        content: SizedBox(
          width: 350,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              TextField(
                controller: idCtrl,
                autofocus: true,
                style: UiText.mono(12, color: c.ink),
                decoration: InputDecoration(
                  labelText: '状态 ID（英文短键，如 $idHint）',
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
              ),
              TextField(
                controller: labelCtrl,
                style: UiText.sans(12, color: c.ink),
                decoration: InputDecoration(
                  labelText: '中文短名（可选）',
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
              ),
              TextField(
                controller: noteCtrl,
                maxLength: 60,
                style: UiText.sans(12, color: c.ink),
                decoration: InputDecoration(
                  labelText: '给 GM 的简短备注（可选）',
                  hintText: noteHint,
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
            onPressed: () {
              final raw = idCtrl.text.trim();
              final label = labelCtrl.text.trim();
              final id = raw.isNotEmpty
                  ? _slugify(raw, 'state')
                  : _slugify(label, 'state');
              Navigator.pop(
                ctx,
                (id: id, label: label, note: noteCtrl.text.trim()),
              );
            },
            child: const Text('选择图片'),
          ),
        ],
      ),
    );
    idCtrl.dispose();
    labelCtrl.dispose();
    noteCtrl.dispose();
    return res;
  }

  Future<void> _editBackdropNote(TextStageBackdropAsset bg) async {
    final c = context.ui;
    final nameCtrl = TextEditingController(text: bg.name);
    final noteCtrl = TextEditingController(text: bg.note);
    final saved = await showDialog<TextStageBackdropAsset>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.raised,
        title: Text(
          '场景背景信息 · ${bg.id}',
          style: UiText.sans(13.5, weight: FontWeight.w600, color: c.ink),
        ),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              TextField(
                controller: nameCtrl,
                style: UiText.sans(12, color: c.ink),
                decoration: InputDecoration(
                  labelText: '场景名',
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
              ),
              TextField(
                controller: noteCtrl,
                maxLength: 80,
                style: UiText.sans(12, color: c.ink),
                decoration: InputDecoration(
                  labelText: '给 GM 的氛围备注',
                  hintText: '如「深夜冷色调 13F 走廊，应急红灯闪烁」',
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
              bg.copyWith(
                name: nameCtrl.text.trim().isEmpty
                    ? bg.name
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
      widget.actions.onUpdateStageBackdrop?.call(saved);
    }
  }

  Widget _buildMountedLibrarySection(
    BuildContext context, {
    required TextPersona? boundProtag,
    required List<TextPersona> linkedItems,
    required List<TextPersona> candidates,
    required Set<String> activeIds,
  }) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: c.panel,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 7,
        children: [
          Row(
            spacing: 6,
            children: [
              Text(
                '来自角色与实体库',
                style: UiText.sans(
                  11,
                  weight: FontWeight.w600,
                  color: c.ink,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: c.control,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: c.border),
                ),
                child: Text(
                  '${linkedItems.length}',
                  style: UiText.mono(9.5, color: c.muted),
                ),
              ),
              const Spacer(),
              if (candidates.isNotEmpty &&
                  widget.actions.onToggleStoryMountedPersona != null)
                PopupMenuButton<String>(
                  tooltip: '从角色与实体库挂载或移出本故事',
                  color: c.raised,
                  onSelected: (pid) =>
                      widget.actions.onToggleStoryMountedPersona!(
                        widget.story.id,
                        pid,
                      ),
                  itemBuilder: (_) => [
                    for (final item in candidates)
                      PopupMenuItem<String>(
                        value: item.id,
                        child: Row(
                          spacing: 8,
                          children: [
                            TextPersonaAvatar(
                              persona: item,
                              imageResolver: widget.imageResolver,
                              size: 22,
                              radius: 5,
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: UiText.sans(12, color: c.ink),
                                  ),
                                  Text(
                                    item.hasStageAssets
                                        ? (item.stageEntity!.layered
                                              ? '分层 · ${item.stageEntity!.poses.length}姿 ${item.stageEntity!.variants.length}表'
                                              : '单图 · ${item.stageEntity!.variants.length}张')
                                        : '纯文字档案',
                                    style: UiText.mono(9.5, color: c.faint),
                                  ),
                                ],
                              ),
                            ),
                            if (widget.story.mountedPersonaIds.contains(
                              item.id,
                            ))
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: CharacterLibraryTone.castDot(c),
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: c.control,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: c.border),
                    ),
                    child: Text(
                      '+ 挂载',
                      style: UiText.sans(10.5, color: c.ink),
                    ),
                  ),
                ),
              if (widget.actions.onOpenCharacterLibrary != null)
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => widget.actions.onOpenCharacterLibrary!(null),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    child: Text(
                      '管理库',
                      style: UiText.sans(10.5, color: c.muted),
                    ),
                  ),
                ),
            ],
          ),
          if (linkedItems.isEmpty)
            Text(
              '点右上角「+ 挂载」即可零拷贝引入全局角色与立绘差分',
              style: UiText.sans(10.5, color: c.faint),
            )
          else
            for (final item in linkedItems)
              (() {
                final isLead = item.id == boundProtag?.id;
                final eff = item.toEffectiveStageEntity();
                final onStage = eff != null && activeIds.contains(eff.id);
                final slotLabel = eff?.defaultSlot?.labelZh;
                final spriteSummary = eff == null
                    ? '纯文字档案'
                    : (eff.layered
                          ? '${eff.poses.length}姿 ${eff.variants.length}表${slotLabel != null ? ' · $slotLabel' : ''}'
                          : '${eff.variants.length}张${slotLabel != null ? ' · $slotLabel' : ''}');
                return InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: eff == null
                      ? () => widget.actions.onOpenCharacterLibrary?.call(
                          item.id,
                        )
                      : () {
                          if (onStage) {
                            widget.actions.onPreviewStageVisual?.call(
                              TextStageCueOp(
                                opIndex: -1,
                                id: eff.id,
                                isLeave: true,
                              ),
                            );
                          } else {
                            widget.actions.onPreviewStageVisual?.call(
                              TextStageCueOp(
                                opIndex: -1,
                                id: eff.id,
                                slot: eff.defaultSlot,
                                scale: eff.defaultScale,
                                flip: eff.defaultFlip,
                              ),
                            );
                          }
                        },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: onStage ? c.raised : c.card,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: onStage ? c.strong : c.border,
                      ),
                    ),
                    child: Row(
                      spacing: 8,
                      children: [
                        TextPersonaAvatar(
                          persona: item,
                          imageResolver: widget.imageResolver,
                          size: 30,
                          radius: 6,
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 2,
                            children: [
                              Row(
                                spacing: 5,
                                children: [
                                  Flexible(
                                    child: Text(
                                      item.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: UiText.sans(
                                        11.5,
                                        weight: FontWeight.w600,
                                        color: c.ink,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4.5,
                                      vertical: 0.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isLead
                                          ? CharacterLibraryTone.leadBg(c)
                                          : CharacterLibraryTone.castBg(c),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: isLead
                                            ? CharacterLibraryTone.leadRim(c)
                                            : CharacterLibraryTone.castRim(c),
                                      ),
                                    ),
                                    child: Text(
                                      isLead
                                          ? '主角'
                                          : (item.isEntity ? '实体' : '参演'),
                                      style: UiText.sans(
                                        9,
                                        weight: FontWeight.w600,
                                        color: isLead
                                            ? CharacterLibraryTone.leadFg(c)
                                            : CharacterLibraryTone.castFg(c),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                '$spriteSummary${eff != null ? (onStage ? ' · 台上' : ' · 点此上台') : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.mono(9.5, color: c.faint),
                              ),
                            ],
                          ),
                        ),
                        if (widget.actions.onOpenCharacterLibrary != null)
                          Tooltip(
                            message: '去角色与实体库编辑',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(4),
                              onTap: () => widget
                                  .actions
                                  .onOpenCharacterLibrary!(item.id),
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: Icon(
                                  Icons.tune_rounded,
                                  size: 13.5,
                                  color: c.muted,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              })(),
        ],
      ),
    );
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
    final targetEntity = entityMap[target.entityId]!;

    Widget miniChip({
      Key? key,
      required String label,
      required bool active,
      required VoidCallback onTap,
    }) {
      return InkWell(
        key: key,
        borderRadius: BorderRadius.circular(5),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 3.5),
          decoration: BoxDecoration(
            color: active ? c.accent.withValues(alpha: .16) : c.control,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: active ? c.accent.withValues(alpha: .55) : c.border,
            ),
          ),
          child: Text(
            label,
            style: UiText.sans(
              10.5,
              weight: active ? FontWeight.w600 : FontWeight.w500,
              color: active ? c.ink : c.muted,
            ),
          ),
        ),
      );
    }

    const previewFxList = <TextStageSpriteFx>[
      TextStageSpriteFx.hit,
      TextStageSpriteFx.startle,
      TextStageSpriteFx.flashIn,
      TextStageSpriteFx.dissolve,
      TextStageSpriteFx.recoil,
      TextStageSpriteFx.nod,
      TextStageSpriteFx.tense,
      TextStageSpriteFx.loom,
    ];

    return Container(
      key: const Key('text-studio-visual-live-fx-card'),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: c.panel,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 7,
        children: [
          Row(
            spacing: 6,
            children: [
              Text(
                '台上特效试演',
                style: UiText.sans(11, weight: FontWeight.w600, color: c.ink),
              ),
              Text(
                '${targetEntity.name} · ${target.slot.labelZh}',
                style: UiText.sans(10.5, color: c.faint),
              ),
              const Spacer(),
              if (target.style == TextStageSpriteStyle.silhouette)
                InkWell(
                  key: const Key('text-studio-visual-reveal-btn'),
                  borderRadius: BorderRadius.circular(5),
                  onTap: () => widget.actions.onPreviewStageVisual?.call(
                    TextStageCueOp(
                      opIndex: -1,
                      id: target.entityId,
                      style: TextStageSpriteStyle.none,
                    ),
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6.5,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: c.accent,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      '揭晓真容',
                      style: UiText.sans(
                        10.5,
                        weight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (visible.length > 1)
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final p in visible)
                  miniChip(
                    label: '${entityMap[p.entityId]!.name}·${p.slot.labelZh}',
                    active: p.entityId == target.entityId,
                    onTap: () =>
                        setState(() => _selectedLiveEntityId = p.entityId),
                  ),
              ],
            ),
          Text('视觉材质 (style)', style: UiText.sans(10, color: c.faint)),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final st in TextStageSpriteStyle.values)
                miniChip(
                  key: Key('text-studio-visual-style-${st.wireName}'),
                  label: st.labelZh,
                  active: target.style == st,
                  onTap: () => widget.actions.onPreviewStageVisual?.call(
                    TextStageCueOp(
                      opIndex: -1,
                      id: target.entityId,
                      style: st,
                    ),
                  ),
                ),
            ],
          ),
          Text('瞬发反馈 (fx)', style: UiText.sans(10, color: c.faint)),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final fx in previewFxList)
                miniChip(
                  key: Key('text-studio-visual-fx-${fx.wireName}'),
                  label: fx.labelZh,
                  active: false,
                  onTap: () => widget.actions.onPreviewStageVisual?.call(
                    TextStageCueOp(
                      opIndex: -1,
                      id: target.entityId,
                      fx: fx,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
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
    final activeIds = {for (final p in live.placements) p.entityId};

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

    return Container(
      key: const Key('text-studio-visual-stage-params-card'),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 9,
        children: [
          // 顶部标题行
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(6),
            child: Row(
              children: [
                Icon(
                  Icons.theater_comedy_outlined,
                  size: 14,
                  color: live.isNotEmpty ? c.accent : c.muted,
                ),
                const SizedBox(width: 6),
                Text(
                  '视觉舞台素材',
                  style: UiText.sans(12, weight: FontWeight.w600, color: c.ink),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5.5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: (totalEntities + totalBgs) > 0
                        ? c.accent.withValues(alpha: .14)
                        : c.control,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    (totalEntities + totalBgs) == 0
                        ? '未配置'
                        : '$totalEntities 实体 · $totalBgs 背景',
                    style: UiText.sans(
                      10,
                      color: (totalEntities + totalBgs) > 0
                          ? c.accent
                          : c.faint,
                    ),
                  ),
                ),
                const Spacer(),
                if (widget.actions.onOpenCodexSection != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: InkWell(
                      key: const Key('text-studio-visual-open-codex-btn'),
                      onTap: () => widget.actions.onOpenCodexSection?.call(
                        'story:${widget.story.id}:backdrops',
                      ),
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        child: Text(
                          '场景画廊 →',
                          style: UiText.sans(10.5, color: c.accent),
                        ),
                      ),
                    ),
                  ),
                if (live.isNotEmpty && widget.actions.onClearStageVisual != null)
                  Tooltip(
                    message: '清空当前舞台与背景',
                    child: InkWell(
                      onTap: widget.actions.onClearStageVisual,
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        child: Text(
                          '清台',
                          style: UiText.sans(10.5, color: c.muted),
                        ),
                      ),
                    ),
                  ),
                Icon(
                  _expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 16,
                  color: c.muted,
                ),
              ],
            ),
          ),

          if (_expanded) ...[
            if (live.placements.isNotEmpty)
              _buildLiveFxPreviewSection(
                context,
                placements: live.placements,
                effectiveEntities: effectiveEntities,
              ),
            if (widget.story.isThirdPartyEngine &&
                (linkedLibraryItems.isNotEmpty ||
                    widget.personas.isNotEmpty ||
                    widget.actions.onOpenCharacterLibrary != null))
              _buildMountedLibrarySection(
                context,
                boundProtag: boundProtag,
                linkedItems: linkedLibraryItems,
                candidates: mountableCandidates,
                activeIds: activeIds,
              ),

            // 三分类微型切换条（本故事临时专属素材）
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: c.control,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                children: [
                  _MiniTabBtn(
                    label: '角色 (${persons.length})',
                    selected: _tab == _VisualPanelTab.persons,
                    onTap: () => setState(() => _tab = _VisualPanelTab.persons),
                  ),
                  _MiniTabBtn(
                    label: '道具·实体 (${propsAndGiants.length})',
                    selected: _tab == _VisualPanelTab.props,
                    onTap: () => setState(() => _tab = _VisualPanelTab.props),
                  ),
                  _MiniTabBtn(
                    label: '背景图 ($totalBgs)',
                    selected: _tab == _VisualPanelTab.backdrops,
                    onTap: () =>
                        setState(() => _tab = _VisualPanelTab.backdrops),
                  ),
                ],
              ),
            ),

            if (_tab == _VisualPanelTab.persons) ...[
              for (final entity in persons)
                _EntityRow(
                  storyId: widget.story.id,
                  entity: entity,
                  onStage: activeIds.contains(entity.id),
                  imageResolver: widget.imageResolver,
                  onEdit: () => _openEntityEditorDialog(entity),
                  onToggleStage: () {
                    if (activeIds.contains(entity.id)) {
                      widget.actions.onPreviewStageVisual?.call(
                        TextStageCueOp(
                          opIndex: -1,
                          id: entity.id,
                          isLeave: true,
                        ),
                      );
                    } else {
                      widget.actions.onPreviewStageVisual?.call(
                        TextStageCueOp(
                          opIndex: -1,
                          id: entity.id,
                          slot: entity.defaultSlot,
                          scale: entity.defaultScale,
                          flip: entity.defaultFlip,
                        ),
                      );
                    }
                  },
                  onDelete: () =>
                      widget.actions.onDeleteStageEntity?.call(entity.id),
                ),
              _AddRowButton(
                label: '新建角色立绘（支持单图 / 身体+头分层）',
                onTap: () => _openCreateEntityDialog(
                  initialKind: TextStageEntityKind.person,
                ),
              ),
            ] else if (_tab == _VisualPanelTab.props) ...[
              for (final entity in propsAndGiants)
                _EntityRow(
                  storyId: widget.story.id,
                  entity: entity,
                  onStage: activeIds.contains(entity.id),
                  imageResolver: widget.imageResolver,
                  onEdit: () => _openEntityEditorDialog(entity),
                  onToggleStage: () {
                    if (activeIds.contains(entity.id)) {
                      widget.actions.onPreviewStageVisual?.call(
                        TextStageCueOp(
                          opIndex: -1,
                          id: entity.id,
                          isLeave: true,
                        ),
                      );
                    } else {
                      widget.actions.onPreviewStageVisual?.call(
                        TextStageCueOp(
                          opIndex: -1,
                          id: entity.id,
                          slot: entity.defaultSlot,
                          scale: entity.defaultScale,
                          flip: entity.defaultFlip,
                        ),
                      );
                    }
                  },
                  onDelete: () =>
                      widget.actions.onDeleteStageEntity?.call(entity.id),
                ),
              _AddRowButton(
                label: '新建道具 / 实体',
                onTap: () => _openCreateEntityDialog(
                  initialKind: TextStageEntityKind.prop,
                ),
              ),
            ] else ...[
              if (live.hasBg)
                Align(
                  alignment: Alignment.centerRight,
                  child: InkWell(
                    onTap: () => widget.actions.onPreviewStageVisual?.call(
                      const TextStageBgOp(
                        opIndex: -1,
                        id: 'none',
                        transition: TextStageBgTransition.fade,
                      ),
                    ),
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        '移除当前背景（保留立绘）',
                        style: UiText.sans(10.5, color: c.muted),
                      ),
                    ),
                  ),
                ),
              for (final bg in backdrops)
                _BackdropRow(
                  storyId: widget.story.id,
                  backdrop: bg,
                  active: live.bgId == bg.id,
                  blurred: live.bgId == bg.id && live.bgBlur,
                  imageResolver: widget.imageResolver,
                  onApplyFade: () => widget.actions.onPreviewStageVisual?.call(
                    TextStageBgOp(
                      opIndex: -1,
                      id: bg.id,
                      transition: TextStageBgTransition.fade,
                      blur: false,
                    ),
                  ),
                  onApplyBlack: () => widget.actions.onPreviewStageVisual?.call(
                    TextStageBgOp(
                      opIndex: -1,
                      id: bg.id,
                      transition: TextStageBgTransition.black,
                      blur: false,
                    ),
                  ),
                  onToggleBlur: () => widget.actions.onPreviewStageVisual?.call(
                    TextStageBgOp(
                      opIndex: -1,
                      id: bg.id,
                      blur: !(live.bgId == bg.id && live.bgBlur),
                    ),
                  ),
                  onEdit: TextWorldAssetRef.isScopedRef(bg.fileName)
                      ? null
                      : () => _editBackdropNote(bg),
                  onDelete: TextWorldAssetRef.isScopedRef(bg.fileName)
                      ? null
                      : () => widget.actions.onDeleteStageBackdrop?.call(bg.id),
                  onManageInCodex: TextWorldAssetRef.isScopedRef(bg.fileName)
                      ? () {
                          final worldRef = TextWorldAssetRef.parseWorldRef(
                            bg.fileName,
                          );
                          final targetKey = worldRef != null
                              ? 'group:${worldRef.groupId}:backdrops'
                              : (TextWorldAssetRef.parseGeneralRef(
                                        bg.fileName,
                                      ) !=
                                      null
                                  ? 'general:backdrops'
                                  : 'story:${widget.story.id}:backdrops');
                          widget.actions.onOpenCodexSection?.call(targetKey);
                        }
                      : null,
                ),
              _AddRowButton(
                label: '导入场景背景图（PNG / JPG / WebP）',
                onTap: () => widget.actions.onImportStageBackdrop?.call(),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _MiniTabBtn extends StatelessWidget {
  const _MiniTabBtn({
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
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 4.5),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? c.card : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            label,
            style: UiText.sans(
              10.5,
              weight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? c.ink : c.muted,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

class _SlotPickerRow extends StatelessWidget {
  const _SlotPickerRow({required this.value, required this.onChanged});

  final TextStageSlot? value;
  final ValueChanged<TextStageSlot?> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(
          value == null
              ? '默认槽位（未指定 · 由 GM 决定）'
              : '默认槽位（${value!.labelZh} · 再点取消）',
          style: UiText.sans(11.5, color: c.muted),
        ),
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final s in TextStageSlot.values)
              ChoiceChip(
                label: Text(
                  '${s.labelZh}(${s.wireName})',
                  style: UiText.sans(10.5, color: c.ink),
                ),
                selected: value == s,
                onSelected: (_) => onChanged(value == s ? null : s),
              ),
          ],
        ),
      ],
    );
  }
}

class _EntityRow extends StatelessWidget {
  const _EntityRow({
    required this.storyId,
    required this.entity,
    required this.onStage,
    required this.imageResolver,
    required this.onEdit,
    required this.onToggleStage,
    required this.onDelete,
  });

  final String storyId;
  final TextStageEntity entity;
  final bool onStage;
  final TextStageImageResolver? imageResolver;
  final VoidCallback onEdit;
  final VoidCallback onToggleStage;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final files = entity.resolveRenderFiles();
    final thumbFile = files.bodyFile ?? files.headFile;
    final thumbProvider = thumbFile == null
        ? null
        : imageResolver?.call(storyId, thumbFile);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: onStage ? c.accent.withValues(alpha: .08) : c.control,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: onStage ? c.accent.withValues(alpha: .35) : c.border,
        ),
      ),
      child: Row(
        spacing: 8,
        children: [
          Container(
            width: 30,
            height: 36,
            decoration: BoxDecoration(
              color: c.page,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: c.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: thumbProvider == null
                ? Icon(Icons.person_outline, size: 15, color: c.faint)
                : Image(image: thumbProvider, fit: BoxFit.contain),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Row(
                  spacing: 5,
                  children: [
                    Flexible(
                      child: Text(
                        entity.name,
                        style: UiText.sans(
                          11.5,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (entity.defaultSlot != null)
                      Text(
                        entity.defaultSlot!.labelZh,
                        style: UiText.sans(10, color: c.faint),
                      ),
                    if (entity.layered)
                      Text('分层', style: UiText.sans(9.5, color: c.accent)),
                    if (entity.defaultFlip)
                      Text('镜像', style: UiText.sans(9.5, color: c.muted)),
                  ],
                ),
                Text(
                  entity.layered
                      ? '${entity.id} · ${entity.poses.length}身体 / ${entity.variants.length}头'
                      : '${entity.id} · ${entity.variants.length} 张状态图',
                  style: UiText.mono(10, color: c.muted),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: onStage ? '退场' : '试演上台',
            onPressed: entity.hasAnyAssets ? onToggleStage : null,
            icon: Icon(
              onStage
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 15,
              color: onStage ? c.accent : c.muted,
            ),
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            padding: EdgeInsets.zero,
          ),
          IconButton(
            tooltip: '编辑与导入图片',
            onPressed: onEdit,
            icon: Icon(Icons.tune_rounded, size: 14, color: c.muted),
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            padding: EdgeInsets.zero,
          ),
          IconButton(
            tooltip: '删除实体',
            onPressed: onDelete,
            icon: Icon(Icons.delete_outline_rounded, size: 14, color: c.faint),
            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            padding: EdgeInsets.zero,
          ),
        ],
      ),
    );
  }
}

class _BackdropRow extends StatelessWidget {
  const _BackdropRow({
    required this.storyId,
    required this.backdrop,
    required this.active,
    required this.blurred,
    required this.imageResolver,
    required this.onApplyFade,
    required this.onApplyBlack,
    required this.onToggleBlur,
    this.onEdit,
    this.onDelete,
    this.onManageInCodex,
  });

  final String storyId;
  final TextStageBackdropAsset backdrop;
  final bool active;
  final bool blurred;
  final TextStageImageResolver? imageResolver;
  final VoidCallback onApplyFade;
  final VoidCallback onApplyBlack;
  final VoidCallback onToggleBlur;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onManageInCodex;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final provider = imageResolver?.call(storyId, backdrop.fileName);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: active ? c.accent.withValues(alpha: .08) : c.control,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: active ? c.accent.withValues(alpha: .35) : c.border,
        ),
      ),
      child: Row(
        spacing: 8,
        children: [
          Container(
            width: 46,
            height: 28,
            decoration: BoxDecoration(
              color: c.page,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: c.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: provider == null
                ? Icon(Icons.landscape_outlined, size: 14, color: c.faint)
                : Image(image: provider, fit: BoxFit.cover),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 1,
              children: [
                Text(
                  backdrop.name,
                  style: UiText.sans(
                    11.5,
                    weight: FontWeight.w600,
                    color: c.ink,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  backdrop.note.isNotEmpty
                      ? '${backdrop.id} · ${backdrop.note}'
                      : backdrop.id,
                  style: UiText.mono(10, color: c.muted),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '渐隐切入',
            onPressed: onApplyFade,
            icon: Icon(
              Icons.wallpaper_rounded,
              size: 14,
              color: active ? c.accent : c.muted,
            ),
            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            padding: EdgeInsets.zero,
          ),
          IconButton(
            tooltip: '黑场硬切',
            onPressed: onApplyBlack,
            icon: Icon(Icons.movie_filter_outlined, size: 14, color: c.muted),
            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            padding: EdgeInsets.zero,
          ),
          IconButton(
            tooltip: blurred ? '取消背景虚化' : '背景微虚化',
            onPressed: onToggleBlur,
            icon: Icon(
              Icons.blur_on_rounded,
              size: 14,
              color: blurred ? c.accent : c.faint,
            ),
            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            padding: EdgeInsets.zero,
          ),
          if (onManageInCodex != null)
            IconButton(
              tooltip: '在设定库中管理',
              onPressed: onManageInCodex,
              icon: Icon(Icons.open_in_new_rounded, size: 13.5, color: c.muted),
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              padding: EdgeInsets.zero,
            )
          else ...[
            if (onEdit != null)
              IconButton(
                tooltip: '编辑备注',
                onPressed: onEdit,
                icon: Icon(Icons.edit_outlined, size: 13.5, color: c.muted),
                constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                padding: EdgeInsets.zero,
              ),
            if (onDelete != null)
              IconButton(
                tooltip: '删除背景',
                onPressed: onDelete,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 14,
                  color: c.faint,
                ),
                constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                padding: EdgeInsets.zero,
              ),
          ],
        ],
      ),
    );
  }
}

class _AssetChip extends StatelessWidget {
  const _AssetChip({
    required this.label,
    required this.sub,
    required this.imageProvider,
    required this.selected,
    required this.onTap,
    required this.onDelete,
  });

  final String label;
  final String sub;
  final ImageProvider? imageProvider;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 4, 4, 4),
        decoration: BoxDecoration(
          color: selected ? c.accent.withValues(alpha: .14) : c.control,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? c.accent.withValues(alpha: .45) : c.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            if (imageProvider != null)
              SizedBox(
                width: 20,
                height: 24,
                child: Image(image: imageProvider!, fit: BoxFit.contain),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: UiText.sans(
                    11,
                    weight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: c.ink,
                  ),
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    style: UiText.sans(9.5, color: c.muted),
                  ),
              ],
            ),
            InkWell(
              onTap: onDelete,
              child: Icon(Icons.close_rounded, size: 13, color: c.faint),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddRowButton extends StatelessWidget {
  const _AddRowButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: c.border),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 5,
          children: [
            Icon(Icons.add_rounded, size: 14, color: c.muted),
            Text(label, style: UiText.sans(11, color: c.muted)),
          ],
        ),
      ),
    );
  }
}
