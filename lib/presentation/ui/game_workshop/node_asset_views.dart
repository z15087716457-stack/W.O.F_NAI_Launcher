import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../data/models/game_project.dart';
import '../../../data/models/orbit_style.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_slider.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import '../world/world_desk.dart';
import '../world/world_shelf.dart';
import 'node_workshop_pages.dart';
import 'orbit_map.dart';
import 'visit_tree.dart';

/* ==========================================================================
   Asset Row #1: 角色与立绘 (Characters & Transparent PNG Sprites)
   ========================================================================== */

class NodeCharsAssetView extends StatefulWidget {
  const NodeCharsAssetView({
    super.key,
    required this.project,
    required this.artwork,
    required this.attach,
    required this.onMutate,
    required this.onOpenStage,
  });

  final GameProject project;
  final ImageProvider Function(String) artwork;
  final Future<String?> Function() attach;
  final VoidCallback onMutate;
  final VoidCallback onOpenStage;

  @override
  State<NodeCharsAssetView> createState() => _NodeCharsAssetViewState();
}

class _NodeCharsAssetViewState extends State<NodeCharsAssetView> {
  String? _selectedId;
  bool _showBustFrame = true;

  GameNodeEngine get e => widget.project.nodeEngine!;
  List<GameCharacterAsset> get chars => e.assets.chars;

  GameCharacterAsset? get _selected =>
      chars.where((c) => c.id == _selectedId).firstOrNull ?? chars.firstOrNull;

  void _addChar() {
    final idx = chars.length + 1;
    final key = 'char_$idx';
    final added = GameCharacterAsset(
      id: 'char:$key',
      charId: key,
      name: '新角色 $idx',
      role: '待定定位',
      defaultSlot: 'rb',
      artwork: 'assets/works/xiu.png',
      bio: '在右侧填写角色设定，或点击更换透明 PNG 立绘。',
    );
    setState(() {
      chars.add(added);
      _selectedId = added.id;
    });
    widget.onMutate();
  }

  Future<void> _pickArtwork(GameCharacterAsset ch) async {
    final digest = await widget.attach();
    if (digest == null || !mounted) return;
    setState(() => ch.artwork = 'art:$digest');
    widget.onMutate();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final sel = _selected;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NodePageHeader(
            title: '角色与立绘',
            subtitle: '项目级 @char:* 稳定引用，透明 PNG 棋盘格检视与 6+1 默认槽位绑定',
            trailing: [
              UiBtn(
                tone: UiBtnTone.ghost,
                size: UiBtnSize.small,
                onTap: () => setState(() => _showBustFrame = !_showBustFrame),
                children: [Text(_showBustFrame ? '隐藏胸像框' : '显示胸像框')],
              ),
              UiBtn(
                tone: UiBtnTone.solid,
                size: UiBtnSize.small,
                onTap: _addChar,
                children: const [UiGlyph(UiGlyphs.plus, size: 13), Text('新增角色')],
              ),
            ],
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                // Character grid
                Expanded(
                  flex: 6,
                  child: chars.isEmpty
                      ? Center(
                          child: Text(
                            '尚无角色立绘，点击右上角「新增角色」',
                            style: UiText.sans(13, color: c.muted),
                          ),
                        )
                      : GridView.builder(
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 220,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.78,
                          ),
                          itemCount: chars.length,
                          itemBuilder: (_, i) {
                            final ch = chars[i];
                            final active = sel?.id == ch.id;
                            final img = NodeWorkshopPalette.resolveImage(
                              ch.artwork,
                              widget.artwork,
                            );
                            return UiPressable(
                              onTap: () => setState(() => _selectedId = ch.id),
                              builder: (_, hover) => Container(
                                clipBehavior: Clip.antiAlias,
                                decoration: BoxDecoration(
                                  color: c.card,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    width: active ? 1.8 : 1.0,
                                    color: active
                                        ? c.goldInk
                                        : hover
                                        ? c.strong
                                        : c.border,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(
                                      child: NodeCheckerboard(
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            if (img != null)
                                              Image(
                                                image: img,
                                                fit: BoxFit.contain,
                                                alignment: Alignment.bottomCenter,
                                                errorBuilder: (_, _, _) => Center(
                                                  child: UiGlyph(
                                                    UiGlyphs.user,
                                                    size: 28,
                                                    color: c.faint,
                                                  ),
                                                ),
                                              ),
                                            if (_showBustFrame)
                                              Positioned(
                                                left: 22,
                                                right: 22,
                                                top: 12,
                                                height: 92,
                                                child: Container(
                                                  decoration: BoxDecoration(
                                                    border: Border.all(
                                                      color: c.goldInk
                                                          .withValues(alpha: 0.75),
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(6),
                                                  ),
                                                ),
                                              ),
                                            Positioned(
                                              right: 6,
                                              top: 6,
                                              child: NodeTagPill(
                                                label: ch.defaultSlot,
                                                color: c.goldInk,
                                                mono: true,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        spacing: 2,
                                        children: [
                                          Text(
                                            ch.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: UiText.sans(
                                              13,
                                              color: c.ink,
                                              weight: FontWeight.w600,
                                            ),
                                          ),
                                          Text(
                                            '${ch.id} · ${ch.role}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: UiText.mono(10.5, color: c.muted),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),

                // Character Inspector
                if (sel != null)
                  SizedBox(
                    width: 310,
                    child: NodeSectionCard(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 10,
                          children: [
                            Row(
                              children: [
                                NodeTagPill(label: sel.id, color: c.goldInk, mono: true),
                                const Spacer(),
                                UiBtn(
                                  tone: UiBtnTone.ghost,
                                  size: UiBtnSize.small,
                                  onTap: () => _pickArtwork(sel),
                                  children: const [
                                    UiGlyph(UiGlyphs.image, size: 12),
                                    Text('换立绘'),
                                  ],
                                ),
                              ],
                            ),
                            Text('角色名', style: UiText.sans(11.5, color: c.muted)),
                            StudioTextField(
                              key: ValueKey('ch-name-${sel.id}'),
                              initialValue: sel.name,
                              onChanged: (v) {
                                sel.name = v;
                                setState(() {});
                                widget.onMutate();
                              },
                            ),
                            Text('定位标签', style: UiText.sans(11.5, color: c.muted)),
                            StudioTextField(
                              key: ValueKey('ch-role-${sel.id}'),
                              initialValue: sel.role,
                              onChanged: (v) {
                                sel.role = v;
                                setState(() {});
                                widget.onMutate();
                              },
                            ),
                            Text('默认舞台槽位', style: UiText.sans(11.5, color: c.muted)),
                            Wrap(
                              spacing: 5,
                              runSpacing: 5,
                              children: [
                                for (final slot in const [
                                  'lt',
                                  'lm',
                                  'lb',
                                  'center',
                                  'rt',
                                  'rm',
                                  'rb',
                                ])
                                  UiBtn(
                                    tone: sel.defaultSlot == slot
                                        ? UiBtnTone.solid
                                        : UiBtnTone.ghost,
                                    size: UiBtnSize.small,
                                    onTap: () {
                                      setState(() => sel.defaultSlot = slot);
                                      widget.onMutate();
                                    },
                                    children: [Text(slot)],
                                  ),
                              ],
                            ),
                            UiBtn(
                              tone: sel.layeredHeadBody
                                  ? UiBtnTone.solid
                                  : UiBtnTone.ghost,
                              size: UiBtnSize.small,
                              onTap: () {
                                setState(
                                  () => sel.layeredHeadBody = !sel.layeredHeadBody,
                                );
                                widget.onMutate();
                              },
                              children: [
                                Text(
                                  sel.layeredHeadBody
                                      ? '头身 1:1 分层立绘：已启用'
                                      : '头身 1:1 分层立绘：关闭',
                                ),
                              ],
                            ),
                            Text('角色简介', style: UiText.sans(11.5, color: c.muted)),
                            StudioTextField(
                              key: ValueKey('ch-bio-${sel.id}'),
                              initialValue: sel.bio,
                              minLines: 3,
                              maxLines: 6,
                              onChanged: (v) {
                                sel.bio = v;
                                widget.onMutate();
                              },
                            ),
                            UiBtn(
                              tone: UiBtnTone.solid,
                              expand: true,
                              onTap: () {
                                e.stageLab.slots[sel.defaultSlot] =
                                    GameStageSprite(
                                      slot: sel.defaultSlot,
                                      charId: sel.charId,
                                      speaking: true,
                                    );
                                e.stageLab.activeSlot = sel.defaultSlot;
                                widget.onMutate();
                                widget.onOpenStage();
                              },
                              children: const [
                                UiGlyph(UiGlyphs.layers, size: 13),
                                Text('送入舞台与声场'),
                              ],
                            ),
                          ],
                        ),
                      ),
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

/* ==========================================================================
   Asset Row #2: 场景与地图 (Scenes & Ambient/Shader Presets)
   ========================================================================== */

class NodeScenesAssetView extends StatefulWidget {
  const NodeScenesAssetView({
    super.key,
    required this.project,
    required this.artwork,
    required this.attach,
    required this.onMutate,
    required this.onOpenStage,
  });

  final GameProject project;
  final ImageProvider Function(String) artwork;
  final Future<String?> Function() attach;
  final VoidCallback onMutate;
  final VoidCallback onOpenStage;

  @override
  State<NodeScenesAssetView> createState() => _NodeScenesAssetViewState();
}

class _NodeScenesAssetViewState extends State<NodeScenesAssetView> {
  GameNodeEngine get e => widget.project.nodeEngine!;

  void _addScene() {
    final idx = e.assets.scenes.length + 1;
    setState(() {
      e.assets.scenes.add(
        GameSceneAsset(
          id: 'bg:scene_$idx',
          name: '新场景 $idx',
          artwork: 'assets/works/light.png',
          ambient: 'none',
          transition: 'fade',
        ),
      );
    });
    widget.onMutate();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NodePageHeader(
            title: '场景与地图',
            subtitle: '管理 Z0 舞台底图、Z1 氛围粒子与 GLSL 氛围滤镜预设',
            trailing: [
              UiBtn(
                tone: UiBtnTone.solid,
                size: UiBtnSize.small,
                onTap: _addScene,
                children: const [UiGlyph(UiGlyphs.plus, size: 13), Text('新增场景')],
              ),
            ],
          ),
          Expanded(
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 340,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: 1.05,
              ),
              itemCount: e.assets.scenes.length,
              itemBuilder: (_, i) {
                final sc = e.assets.scenes[i];
                final img = NodeWorkshopPalette.resolveImage(
                  sc.artwork,
                  widget.artwork,
                );
                return NodeSectionCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(11),
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (img != null)
                                Image(
                                  image: img,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Container(
                                    color: c.panel,
                                    child: Center(
                                      child: UiGlyph(
                                        UiGlyphs.landscape,
                                        color: c.faint,
                                      ),
                                    ),
                                  ),
                                ),
                              Positioned(
                                left: 8,
                                top: 8,
                                child: NodeTagPill(
                                  label: sc.id,
                                  color: Colors.white,
                                  mono: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 8,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    sc.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: UiText.sans(
                                      13.5,
                                      color: c.ink,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                UiBtn(
                                  tone: UiBtnTone.ghost,
                                  size: UiBtnSize.small,
                                  onTap: () async {
                                    final digest = await widget.attach();
                                    if (digest != null && mounted) {
                                      setState(() => sc.artwork = 'art:$digest');
                                      widget.onMutate();
                                    }
                                  },
                                  children: const [Text('换图')],
                                ),
                              ],
                            ),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final amb in const [
                                  ('none', '无粒子'),
                                  ('rain', '春雨'),
                                  ('snow', '降雪'),
                                  ('embers', '暖光'),
                                ])
                                  UiBtn(
                                    tone: sc.ambient == amb.$1
                                        ? UiBtnTone.solid
                                        : UiBtnTone.ghost,
                                    size: UiBtnSize.small,
                                    onTap: () {
                                      setState(() => sc.ambient = amb.$1);
                                      widget.onMutate();
                                    },
                                    children: [Text(amb.$2)],
                                  ),
                              ],
                            ),
                            UiBtn(
                              tone: UiBtnTone.ghost,
                              size: UiBtnSize.small,
                              expand: true,
                              onTap: () {
                                e.stageLab.bg = sc.artwork;
                                e.stageLab.ambient = sc.ambient;
                                e.stageLab.shader = sc.shader;
                                widget.onMutate();
                                widget.onOpenStage();
                              },
                              children: const [Text('设为当前舞台底图')],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/* ==========================================================================
   Asset Row #3: 剧情与台本 (Script Beats & Choice Routing)
   ========================================================================== */

class NodeScriptsAssetView extends StatefulWidget {
  const NodeScriptsAssetView({
    super.key,
    required this.session,
    required this.onMutate,
    required this.onPlayFromBeat,
  });

  final GameNodeSession session;
  final VoidCallback onMutate;
  final ValueChanged<String> onPlayFromBeat;

  @override
  State<NodeScriptsAssetView> createState() => _NodeScriptsAssetViewState();
}

class _NodeScriptsAssetViewState extends State<NodeScriptsAssetView> {
  GameNodeEngine get e => widget.session.engine;

  void _addBeat() {
    final n = e.assets.scriptLines.length + 1;
    final id = 'L${n.toString().padLeft(2, '0')}';
    setState(() {
      e.assets.scriptLines.add(
        GameScriptLine(
          id: id,
          title: '${n.toString().padLeft(2, '0')} · 新剧情段落',
          bg: e.assets.scenes.firstOrNull?.artwork ?? 'assets/works/sea.png',
          speaker: e.assets.chars.firstOrNull?.name ?? '旁白',
          text: '请输入本幕对白内容。',
        ),
      );
    });
    widget.onMutate();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final lines = e.assets.scriptLines;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NodePageHeader(
            title: '剧情与台本',
            subtitle: '结构化段落列表，支持分支跳转与一键「从这幕试玩」',
            trailing: [
              UiBtn(
                tone: UiBtnTone.solid,
                size: UiBtnSize.small,
                onTap: _addBeat,
                children: const [UiGlyph(UiGlyphs.plus, size: 13), Text('新增段落')],
              ),
            ],
          ),
          Expanded(
            child: lines.isEmpty
                ? Center(
                    child: Text(
                      '当前项目尚无剧情段落（棋盘/解谜类作品可按需补充过场台本）',
                      style: UiText.sans(13, color: c.muted),
                    ),
                  )
                : ListView.separated(
                    itemCount: lines.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final line = lines[i];
                      return NodeSectionCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 8,
                          children: [
                            Row(
                              spacing: 8,
                              children: [
                                NodeTagPill(label: line.id, color: c.goldInk, mono: true),
                                Expanded(
                                  child: Text(
                                    '${line.title} · ${line.speaker.isEmpty ? "旁白" : line.speaker}',
                                    style: UiText.sans(
                                      13.5,
                                      color: c.ink,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (line.triggerQte)
                                  NodeTagPill(label: '60fps QTE', color: c.goldInk),
                                if (line.isEnding)
                                  NodeTagPill(label: line.endingTitle!, color: c.ok),
                                UiBtn(
                                  tone: UiBtnTone.ghost,
                                  size: UiBtnSize.small,
                                  onTap: () => widget.onPlayFromBeat(line.id),
                                  children: const [
                                    UiGlyph(UiGlyphs.play, size: 12),
                                    Text('从这幕试玩'),
                                  ],
                                ),
                              ],
                            ),
                            StudioTextField(
                              key: ValueKey('script-line-${line.id}'),
                              initialValue: line.text,
                              minLines: 2,
                              maxLines: 4,
                              onChanged: (v) {
                                line.text = v;
                                widget.onMutate();
                              },
                            ),
                            if (line.choices.isNotEmpty)
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final ch in line.choices)
                                    NodeTagPill(
                                      label: '${ch.label} -> ${ch.nextLineId}',
                                      color: c.muted,
                                    ),
                                ],
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/* ==========================================================================
   Asset Row #4: 数据与道具 (Editable Numeric Tables Live-Synced to Runtime)
   ========================================================================== */

class NodeTablesAssetView extends StatefulWidget {
  const NodeTablesAssetView({
    super.key,
    required this.session,
    required this.onMutate,
  });

  final GameNodeSession session;
  final VoidCallback onMutate;

  @override
  State<NodeTablesAssetView> createState() => _NodeTablesAssetViewState();
}

class _NodeTablesAssetViewState extends State<NodeTablesAssetView> {
  String? _activeTableId;

  GameNodeEngine get e => widget.session.engine;
  List<GameDataTable> get tables => e.assets.tables;

  GameDataTable? get _active =>
      tables.where((t) => t.id == _activeTableId).firstOrNull ??
      tables.firstOrNull;

  Future<void> _createTableDialog() async {
    var name = '';
    final ok = await showStudioDialog<bool>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        title: '新建自定义数据表',
        subtitle: '可用于管理装备、敌人、技能、商店货品或配方数值',
        glyph: UiGlyphs.grid,
        width: 420,
        body: StudioTextField(
          hint: '例如：武器属性表 / 商店货单',
          onChanged: (v) => name = v,
        ),
        actions: [
          StudioDialogBtn(
            label: '取消',
            onPressed: () => Navigator.pop(ctx),
          ),
          StudioDialogBtn(
            label: '创建',
            tone: StudioDialogBtnTone.primary,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok == true && name.trim().isNotEmpty && mounted) {
      final id = 'table:${const Uuid().v4().substring(0, 6)}';
      setState(() {
        tables.add(
          GameDataTable(
            id: id,
            name: name.trim(),
            description: '自定义结构化数据表，可在状态/分支/JS 节点中直接读取。',
            rows: [
              GameDataRow(
                id: 'row_1',
                name: '示例条目',
                numValue: 10,
                effect: '双击或输入即可修改数值',
              ),
            ],
          ),
        );
        _activeTableId = id;
      });
      widget.onMutate();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final table = _active;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NodePageHeader(
            title: '数据与道具',
            subtitle: '结构化数值表直接与运行态同步（例如修改 SLG 兵种 ATK 立即在棋盘生效）',
            trailing: [
              UiBtn(
                tone: UiBtnTone.solid,
                size: UiBtnSize.small,
                onTap: _createTableDialog,
                children: const [UiGlyph(UiGlyphs.plus, size: 13), Text('新建数据表')],
              ),
            ],
          ),
          if (tables.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in tables)
                    UiBtn(
                      tone: t.id == table?.id ? UiBtnTone.solid : UiBtnTone.ghost,
                      size: UiBtnSize.small,
                      onTap: () => setState(() => _activeTableId = t.id),
                      children: [Text('${t.name} (${t.rows.length})')],
                    ),
                ],
              ),
            ),
          Expanded(
            child: table == null
                ? Center(
                    child: Text('尚无数据表', style: UiText.sans(13, color: c.muted)),
                  )
                : NodeSectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 3,
                                children: [
                                  Text(
                                    table.name,
                                    style: UiText.sans(
                                      14,
                                      color: c.ink,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                  if (table.description.isNotEmpty)
                                    Text(
                                      table.description,
                                      style: UiText.sans(12, color: c.muted),
                                    ),
                                ],
                              ),
                            ),
                            UiBtn(
                              tone: UiBtnTone.ghost,
                              size: UiBtnSize.small,
                              onTap: () {
                                setState(() {
                                  table.rows.add(
                                    GameDataRow(
                                      id: 'row_${table.rows.length + 1}',
                                      name: '新条目 ${table.rows.length + 1}',
                                      numValue: 10,
                                      effect: '新增条目说明',
                                    ),
                                  );
                                });
                                widget.onMutate();
                              },
                              children: const [
                                UiGlyph(UiGlyphs.plus, size: 12),
                                Text('添加行'),
                              ],
                            ),
                          ],
                        ),
                        Expanded(
                          child: ListView.separated(
                            itemCount: table.rows.length,
                            separatorBuilder: (_, _) =>
                                Divider(height: 12, color: c.line),
                            itemBuilder: (_, i) {
                              final row = table.rows[i];
                              return Row(
                                spacing: 10,
                                children: [
                                  SizedBox(
                                    width: 110,
                                    child: Text(
                                      row.id,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: UiText.mono(11, color: c.faint),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: StudioTextField(
                                      key: ValueKey('tbl-name-${table.id}-${row.id}'),
                                      initialValue: row.name,
                                      onChanged: (v) {
                                        row.name = v;
                                        widget.onMutate();
                                      },
                                    ),
                                  ),
                                  SizedBox(
                                    width: 84,
                                    child: StudioTextField(
                                      key: ValueKey('tbl-num-${table.id}-${row.id}'),
                                      initialValue: '${row.numValue}',
                                      onChanged: (v) {
                                        final parsed = num.tryParse(v.trim());
                                        if (parsed != null) {
                                          row.numValue = parsed;
                                          widget.session.syncFromAssetTables();
                                          widget.onMutate();
                                        }
                                      },
                                    ),
                                  ),
                                  Expanded(
                                    flex: 3,
                                    child: StudioTextField(
                                      key: ValueKey('tbl-fx-${table.id}-${row.id}'),
                                      initialValue: row.effect,
                                      onChanged: (v) {
                                        row.effect = v;
                                        widget.onMutate();
                                      },
                                    ),
                                  ),
                                ],
                              );
                            },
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

/* ==========================================================================
   Asset Row #5: 音频与 CG (4-Bus Tracks + Persistent CG Gallery)
   ========================================================================== */

class NodeMediaAssetView extends StatefulWidget {
  const NodeMediaAssetView({
    super.key,
    required this.project,
    required this.artwork,
    required this.onMutate,
  });

  final GameProject project;
  final ImageProvider Function(String) artwork;
  final VoidCallback onMutate;

  @override
  State<NodeMediaAssetView> createState() => _NodeMediaAssetViewState();
}

class _NodeMediaAssetViewState extends State<NodeMediaAssetView> {
  GameNodeEngine get e => widget.project.nodeEngine!;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const NodePageHeader(
          title: '音频与 CG 鉴赏',
          subtitle: '4 轨声场音轨清单，以及随跨周目持久层解锁的 CG 图鉴',
        ),
        NodeSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Text(
                '4 轨音频资产 (${e.assets.audioTracks.length})',
                style: UiText.sans(14, color: c.ink, weight: FontWeight.w600),
              ),
              for (final track in e.assets.audioTracks)
                Row(
                  spacing: 10,
                  children: [
                    NodeTagPill(label: track.bus.toUpperCase(), color: c.goldInk, mono: true),
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(track.name, style: UiText.sans(13, color: c.ink)),
                          Text(
                            '${track.id} · ${track.file} · ${track.duration}',
                            style: UiText.mono(10.5, color: c.muted),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 140,
                      child: UiSlider(
                        value: (track.volume / 100.0).clamp(0.0, 1.0),
                        divisions: 100,
                        onChanged: (v) {
                          setState(() => track.volume = (v * 100).round());
                          widget.onMutate();
                        },
                      ),
                    ),
                    SizedBox(
                      width: 34,
                      child: Text(
                        '${track.volume}%',
                        style: UiText.mono(11, color: c.muted),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'CG 鉴赏库 (已解锁 ${e.persistent.unlockedCgs.length}/${e.assets.cgGallery.length})',
          style: UiText.sans(14, color: c.ink, weight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final cg in e.assets.cgGallery)
              _cgCard(c, cg),
          ],
        ),
      ],
    );
  }

  Widget _cgCard(UiColors c, GameCgEntry cg) {
    final unlocked = e.persistent.unlockedCgs.contains(cg.id);
    final img = NodeWorkshopPalette.resolveImage(cg.artwork, widget.artwork);
    return SizedBox(
      width: 248,
      child: NodeSectionCard(
        padding: EdgeInsets.zero,
        borderColor: unlocked ? c.goldInk : c.border,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 134,
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (img != null)
                      Opacity(
                        opacity: unlocked ? 1.0 : 0.28,
                        child: Image(
                          image: img,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    Positioned(
                      right: 8,
                      top: 8,
                      child: NodeTagPill(
                        label: unlocked ? '已解锁' : '未解锁',
                        color: unlocked ? c.ok : c.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cg.title,
                          style: UiText.sans(13, color: c.ink, weight: FontWeight.w600),
                        ),
                        Text(cg.tag, style: UiText.sans(11, color: c.muted)),
                      ],
                    ),
                  ),
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    size: UiBtnSize.small,
                    onTap: () {
                      setState(() {
                        if (unlocked) {
                          e.persistent.unlockedCgs.remove(cg.id);
                        } else {
                          e.persistent.unlockedCgs.add(cg.id);
                        }
                      });
                      widget.onMutate();
                    },
                    children: [Text(unlocked ? '重置' : '测试解锁')],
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

/* ==========================================================================
   Asset Row #6: 世界书与词条 (Directly Embeds WorldDesk + Live Trigger Tester)
   ========================================================================== */

class NodeWorldAssetView extends StatefulWidget {
  const NodeWorldAssetView({
    super.key,
    required this.project,
    required this.shelf,
    required this.artwork,
    required this.attach,
    required this.onEdit,
  });

  final GameProject project;
  final WorldShelf? shelf;
  final ImageProvider Function(String) artwork;
  final Future<String?> Function() attach;
  final void Function(VoidCallback) onEdit;

  @override
  State<NodeWorldAssetView> createState() => _NodeWorldAssetViewState();
}

class _NodeWorldAssetViewState extends State<NodeWorldAssetView> {
  String _probeText = '我们在临海站台等末班电车，手里拿着旧票根';

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    widget.project.world ??= GameWorld(categories: ['角色', '地点', '规则', '物品']);
    final world = widget.project.world!;
    final matched = GameWorldMatcher.match(world, _probeText);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const NodePageHeader(
          title: '世界书与词条',
          subtitle: '直接复用 Studio 原生 WorldDesk，并提供下方关键词触发实时模拟器',
        ),
        NodeSectionCard(
          padding: const EdgeInsets.all(14),
          borderColor: NodeWorkshopPalette.shellGoldBorder(c),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(
                '关键词实时触发测试（命中 ${matched.length} 条词条）',
                style: UiText.sans(13, color: c.ink, weight: FontWeight.w600),
              ),
              StudioTextField(
                initialValue: _probeText,
                hint: '输入测试台词或玩家指令，立即验证世界书命中结果…',
                onChanged: (v) => setState(() => _probeText = v),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final hit in matched)
                    NodeTagPill(
                      label: '${hit.name} (${hit.category})',
                      color: c.goldInk,
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        WorldDesk(
          world: world,
          title: widget.project.title,
          shelf: widget.shelf,
          change: widget.onEdit,
          banner: widget.project.jacket['banner'],
          pictures: widget.project.artworkIds.toSet(),
          artwork: widget.artwork,
          attach: widget.attach,
        ),
      ],
    );
  }
}

/* ==========================================================================
   Subgraph Library & 11+1 Core Primitives View (`子图与节点库`)
   ========================================================================== */

class NodeSubgraphsLibraryView extends StatefulWidget {
  const NodeSubgraphsLibraryView({
    super.key,
    required this.project,
    required this.onMutate,
    required this.onInstallAndOpenGraph,
  });

  final GameProject project;
  final VoidCallback onMutate;
  final VoidCallback onInstallAndOpenGraph;

  @override
  State<NodeSubgraphsLibraryView> createState() =>
      _NodeSubgraphsLibraryViewState();
}

class _NodeSubgraphsLibraryViewState extends State<NodeSubgraphsLibraryView> {
  GameNodeEngine get e => widget.project.nodeEngine!;

  void _installTemplate(GameSubgraphTemplate tpl) {
    final node = GameGraphNode(
      id: 'n_${const Uuid().v4().substring(0, 8)}',
      kind: NodePrimitiveKind.subgraph,
      title: '子图：${tpl.name}',
      x: 160 + (e.graph.nodes.length % 4) * 52,
      y: 140 + (e.graph.nodes.length % 3) * 44,
      summary: '${tpl.graph.nodes.length} 节点封装 · 双击钻入',
      subgraphRef: tpl.id,
      internal: tpl.graph.deepCopy(),
    );
    e.graph.nodes.add(node);
    widget.onMutate();
    widget.onInstallAndOpenGraph();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const NodePageHeader(
          title: '子图与 11+1 核心节点库',
          subtitle: '可复用子图支持一键装入画布，或反向挂载到标准 RP 中运行结构化规则',
        ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final tpl in e.subgraphs)
              SizedBox(
                width: 310,
                child: NodeSectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              tpl.name,
                              style: UiText.sans(
                                14,
                                color: c.ink,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                          NodeTagPill(
                            label: '${tpl.graph.nodes.length} 节点',
                            color: c.goldInk,
                            mono: true,
                          ),
                        ],
                      ),
                      Text(tpl.genre, style: UiText.sans(11.5, color: c.muted)),
                      Text(
                        tpl.summary,
                        style: UiText.sans(12, color: c.ink, height: 1.5),
                      ),
                      if (tpl.rpHook.isNotEmpty)
                        Text(
                          'RP 桥接：${tpl.rpHook}',
                          style: UiText.sans(11, color: c.muted),
                        ),
                      Row(
                        spacing: 8,
                        children: [
                          UiBtn(
                            tone: UiBtnTone.solid,
                            size: UiBtnSize.small,
                            onTap: () => _installTemplate(tpl),
                            children: const [
                              UiGlyph(UiGlyphs.plus, size: 12),
                              Text('装入画布'),
                            ],
                          ),
                          if (tpl.rpMountable)
                            UiBtn(
                              tone: e.rpMountedSubgraphs.contains(tpl.id)
                                  ? UiBtnTone.accent
                                  : UiBtnTone.ghost,
                              size: UiBtnSize.small,
                              onTap: () {
                                setState(() {
                                  if (e.rpMountedSubgraphs.contains(tpl.id)) {
                                    e.rpMountedSubgraphs.remove(tpl.id);
                                  } else {
                                    e.rpMountedSubgraphs.add(tpl.id);
                                  }
                                });
                                widget.onMutate();
                              },
                              children: [
                                Text(
                                  e.rpMountedSubgraphs.contains(tpl.id)
                                      ? '已挂载 RP'
                                      : '挂载标准 RP',
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 22),
        Text(
          '11+1 正交核心原语一览',
          style: UiText.sans(14.5, color: c.ink, weight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final kind in NodePrimitiveKind.values)
              SizedBox(
                width: 240,
                child: NodeSectionCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Row(
                        spacing: 6,
                        children: [
                          NodeTagPill(
                            label: kind.shortLabel,
                            color: NodeWorkshopPalette.groupColor(kind.group, c),
                            mono: true,
                          ),
                          Expanded(
                            child: Text(
                              kind.displayName,
                              style: UiText.sans(
                                12.5,
                                color: c.ink,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        kind.description,
                        style: UiText.sans(11.5, color: c.muted, height: 1.45),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/* ==========================================================================
   Branching Worldlines View (`分支世界线` — Directly Reuses OrbitMap & VisitTree!)
   ========================================================================== */

class NodeWorldlinesView extends StatefulWidget {
  const NodeWorldlinesView({
    super.key,
    required this.session,
    required this.orbit,
    required this.onMutate,
    required this.onReturnToDesk,
  });

  final GameNodeSession session;
  final OrbitActions? orbit;
  final VoidCallback onMutate;
  final VoidCallback onReturnToDesk;

  @override
  State<NodeWorldlinesView> createState() => _NodeWorldlinesViewState();
}

class _NodeWorldlinesViewState extends State<NodeWorldlinesView> {
  String? _inspectedId;

  GameNodeEngine get e => widget.session.engine;

  GameWorldlineNode? get _inspected {
    final targetId = _inspectedId ?? e.currentWorldlineId;
    return e.worldlines.where((w) => w.id == targetId).firstOrNull ??
        e.worldlines.lastOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final list = e.worldlines;
    if (list.isEmpty) {
      return Center(
        child: Text(
          '尚无世界线分支记录，请在创作台或试玩中推进剧情与选择。',
          style: UiText.sans(13, color: c.muted),
        ),
      );
    }

    final currentId = list.any((w) => w.id == e.currentWorldlineId)
        ? e.currentWorldlineId
        : list.last.id;
    final sel = _inspected ?? list.last;

    final visitRows = <VisitRow<String>>[
      for (final w in list)
        (
          id: w.id,
          parent: w.parentId,
          title: '${w.starred ? "★ " : ""}${w.title}',
          action: '${w.tag} · ${w.timestamp}',
          note: w.note.isNotEmpty ? w.note : w.summary,
        ),
    ];

    final tree = VisitTree<String>(
      rows: visitRows,
      head: list.first.id,
      current: currentId,
      select: (id) => setState(() => _inspectedId = id),
    );

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          NodePageHeader(
            title: '分支世界线 (OrbitMap)',
            subtitle: '复用 Studio 原生星轨分叉树 · 点击任意节点可回溯并从该处开出新世界线',
            trailing: [
              NodeTagPill(
                label: '共 ${list.length} 个检查点',
                color: c.goldInk,
                mono: true,
              ),
            ],
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                Expanded(
                  flex: 6,
                  child: NodeSectionCard(
                    padding: EdgeInsets.zero,
                    child: OrbitMap<String>(
                      tree: tree,
                      actions: widget.orbit,
                      heading: widget.session.project.title,
                    ),
                  ),
                ),
                SizedBox(
                  width: 310,
                  child: NodeSectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        Row(
                          children: [
                            NodeTagPill(label: sel.tag, color: c.goldInk),
                            const Spacer(),
                            UiIconBox(
                              glyph: UiGlyphs.star,
                              color: sel.starred ? c.star : c.muted,
                              tooltip: sel.starred ? '取消星标' : '设为星标节点',
                              onTap: () {
                                setState(() {
                                  widget.session.toggleWorldlineStar(sel.id);
                                });
                                widget.onMutate();
                              },
                            ),
                          ],
                        ),
                        Text(
                          sel.title,
                          style: UiText.sans(
                            15,
                            color: c.ink,
                            weight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          sel.summary,
                          style: UiText.sans(12.5, color: c.muted, height: 1.5),
                        ),
                        Text('分支批注', style: UiText.sans(11.5, color: c.muted)),
                        StudioTextField(
                          key: ValueKey('wl-note-${sel.id}'),
                          initialValue: sel.note,
                          hint: '记录这条世界线的路线说明…',
                          minLines: 2,
                          maxLines: 4,
                          onChanged: (v) {
                            widget.session.setWorldlineNote(sel.id, v);
                            widget.onMutate();
                          },
                        ),
                        const Spacer(),
                        UiBtn(
                          key: const Key('worldline-jump-btn'),
                          tone: UiBtnTone.solid,
                          expand: true,
                          onTap: () {
                            widget.session.jumpWorldline(sel.id);
                            widget.onMutate();
                            widget.onReturnToDesk();
                          },
                          children: const [
                            UiGlyph(UiGlyphs.undo, size: 13),
                            Text('回溯至此并开新分支'),
                          ],
                        ),
                      ],
                    ),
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

/* ==========================================================================
   State, Persistence & Seed View (`状态与存档`)
   ========================================================================== */

class NodeStateSaveView extends StatefulWidget {
  const NodeStateSaveView({
    super.key,
    required this.session,
    required this.onMutate,
  });

  final GameNodeSession session;
  final VoidCallback onMutate;

  @override
  State<NodeStateSaveView> createState() => _NodeStateSaveViewState();
}

class _NodeStateSaveViewState extends State<NodeStateSaveView> {
  GameNodeEngine get e => widget.session.engine;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    const encoder = JsonEncoder.withIndent('  ');
    final jsonText = encoder.convert(widget.session.liveStateSummary());

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        NodePageHeader(
          title: '权威状态与跨周目持久层',
          subtitle: '单一确定性 JSON 真值源 · 支持可重放随机种子与跨周目已读/CG/结局保留',
          trailing: [
            UiBtn(
              tone: UiBtnTone.ghost,
              size: UiBtnSize.small,
              onTap: () {
                setState(() {
                  e.persistent.seenLines.clear();
                  e.persistent.unlockedCgs.clear();
                  e.persistent.endings.clear();
                });
                widget.onMutate();
              },
              children: const [UiGlyph(UiGlyphs.trash, size: 13), Text('清空跨周目记录')],
            ),
          ],
        ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            SizedBox(
              width: 240,
              child: NodeSectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text('可重放 PRNG 种子', style: UiText.sans(12, color: c.muted)),
                    StudioTextField(
                      initialValue: '${e.runtimeSeed}',
                      onChanged: (v) {
                        final parsed = int.tryParse(v.trim());
                        if (parsed != null) {
                          e.runtimeSeed = parsed;
                          widget.onMutate();
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 220,
              child: NodeSectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text('已读段落 (seenLines)', style: UiText.sans(12, color: c.muted)),
                    Text(
                      '${e.persistent.seenLines.length}',
                      style: UiText.mono(22, color: c.goldInk, weight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 220,
              child: NodeSectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text('已达成结局 (endings)', style: UiText.sans(12, color: c.muted)),
                    Text(
                      '${e.persistent.endings.length}',
                      style: UiText.mono(22, color: c.ok, weight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        NodeSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(
                '实时状态快照 (Live JSON)',
                style: UiText.sans(13.5, color: c.ink, weight: FontWeight.w600),
              ),
              SelectableText(
                jsonText,
                style: UiText.mono(11.5, color: c.muted, height: 1.5),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/* ==========================================================================
   Static Graph & Asset Diagnostics View (`检查与诊断`)
   ========================================================================== */

class NodeDiagnosticsView extends StatelessWidget {
  const NodeDiagnosticsView({
    super.key,
    required this.project,
    required this.onJumpToNode,
  });

  final GameProject project;
  final ValueChanged<String?> onJumpToNode;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final report = GameNodeDiagnostics.analyze(project);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        NodePageHeader(
          title: '静态检查与发布诊断',
          subtitle: '自动校验端口类型、孤立节点、自定义 JS 括号语法、剧情链接与世界书状态',
          trailing: [
            NodeTagPill(
              label: report.canPublish ? '可以发布' : '存在阻塞项',
              color: report.canPublish ? c.ok : c.error,
            ),
            NodeTagPill(label: '通过 ${report.okCount}', color: c.ok, mono: true),
            NodeTagPill(label: '警告 ${report.warnCount}', color: c.warn, mono: true),
            NodeTagPill(label: '错误 ${report.errorCount}', color: c.error, mono: true),
          ],
        ),
        for (final item in report.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: NodeSectionCard(
              borderColor: switch (item.level) {
                GameDiagnosticLevel.error => c.error.withValues(alpha: 0.55),
                GameDiagnosticLevel.warn => c.warn.withValues(alpha: 0.45),
                GameDiagnosticLevel.ok => c.border,
              },
              child: Row(
                spacing: 12,
                children: [
                  UiGlyph(
                    switch (item.level) {
                      GameDiagnosticLevel.error => UiGlyphs.alert,
                      GameDiagnosticLevel.warn => UiGlyphs.infoCircle,
                      GameDiagnosticLevel.ok => UiGlyphs.check,
                    },
                    size: 18,
                    color: switch (item.level) {
                      GameDiagnosticLevel.error => c.error,
                      GameDiagnosticLevel.warn => c.warn,
                      GameDiagnosticLevel.ok => c.ok,
                    },
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Text(
                          item.title,
                          style: UiText.sans(
                            13.5,
                            color: c.ink,
                            weight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          item.detail,
                          style: UiText.sans(12, color: c.muted, height: 1.45),
                        ),
                      ],
                    ),
                  ),
                  if (item.nodeId != null)
                    UiBtn(
                      tone: UiBtnTone.ghost,
                      size: UiBtnSize.small,
                      onTap: () => onJumpToNode(item.nodeId),
                      children: const [Text('定位节点')],
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/* ==========================================================================
   Project Overview View (`项目概览`)
   ========================================================================== */

class NodeProjectOverviewView extends StatefulWidget {
  const NodeProjectOverviewView({
    super.key,
    required this.project,
    required this.onMutate,
    required this.onPlay,
    required this.onPublish,
    required this.onExport,
  });

  final GameProject project;
  final VoidCallback onMutate;
  final VoidCallback onPlay;
  final VoidCallback onPublish;
  final VoidCallback onExport;

  @override
  State<NodeProjectOverviewView> createState() => _NodeProjectOverviewViewState();
}

class _NodeProjectOverviewViewState extends State<NodeProjectOverviewView> {
  GameNodeEngine get e => widget.project.nodeEngine!;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final tint = NodeWorkshopPalette.projectTint(widget.project, c);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        NodeSectionCard(
          borderColor: tint.withValues(alpha: 0.45),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  NodeTagPill(label: 'wof-game/2 节点画布引擎', color: c.goldInk, mono: true),
                  NodeTagPill(label: e.genre.label, color: tint),
                  NodeTagPill(
                    label: '${e.graph.nodes.length} 节点 · ${e.graph.edges.length} 连线',
                    color: c.muted,
                    mono: true,
                  ),
                ],
              ),
              StudioTextField(
                initialValue: widget.project.title,
                hint: '作品标题',
                onChanged: (v) {
                  widget.project.title = v;
                  widget.onMutate();
                },
              ),
              StudioTextField(
                initialValue: widget.project.description,
                hint: '作品简介',
                minLines: 2,
                maxLines: 5,
                onChanged: (v) {
                  widget.project.description = v;
                  widget.onMutate();
                },
              ),
              Text('玩法题材与作品封面点缀色（Option B 仅作用于创作舞台）', style: UiText.sans(12, color: c.muted)),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in GameGenrePreset.values)
                    UiBtn(
                      tone: e.genre == preset ? UiBtnTone.solid : UiBtnTone.ghost,
                      size: UiBtnSize.small,
                      onTap: () {
                        setState(() {
                          e.genre = preset;
                          e.tintHex = null;
                        });
                        widget.onMutate();
                      },
                      children: [Text(preset.label)],
                    ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  UiBtn(
                    tone: UiBtnTone.solid,
                    onTap: widget.onPlay,
                    children: const [UiGlyph(UiGlyphs.play, size: 14), Text('立即试玩')],
                  ),
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    onTap: widget.onPublish,
                    children: const [UiGlyph(UiGlyphs.upload, size: 14), Text('发布到作品库')],
                  ),
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    onTap: widget.onExport,
                    children: const [UiGlyph(UiGlyphs.external, size: 14), Text('导出工程')],
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
