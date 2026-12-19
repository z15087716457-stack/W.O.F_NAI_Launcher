import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../data/models/game_project.dart';
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_slider.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import 'node_stage_runtime.dart';
import 'node_workshop_pages.dart';

/// Adaptive default Creative Desk (`创作台`) aligned with the finalized V5 prototype:
/// - `gal` / `custom`: Blurred ambient backdrop + live 5-layer stage monitor +
///   horizontal storyboard filmstrip reel + right `段落 / 演出` inspector.
/// - `slg` / `avg` / `trpg`: Live interactive game board + right quick-tuning
///   parameter inspector + live node execution log feed.
class NodeCreativeDeskView extends StatefulWidget {
  const NodeCreativeDeskView({
    super.key,
    required this.session,
    required this.artwork,
    required this.onMutate,
    required this.onNavigate,
    required this.onOpenPlay,
  });

  final GameNodeSession session;
  final ImageProvider Function(String) artwork;
  final VoidCallback onMutate;
  final ValueChanged<NodeWorkshopPage> onNavigate;
  final VoidCallback onOpenPlay;

  @override
  State<NodeCreativeDeskView> createState() => _NodeCreativeDeskViewState();
}

class _NodeCreativeDeskViewState extends State<NodeCreativeDeskView> {
  String _inspectorTab = 'beat'; // 'beat' | 'stage'
  bool _inspectorVisible = true;

  GameNodeSession get s => widget.session;
  GameProject get p => s.project;
  GameNodeEngine get e => s.engine;

  void _addNewBeat() {
    final nextNum = e.assets.scriptLines.length + 1;
    final id = 'L${nextNum.toString().padLeft(2, '0')}';
    final current = s.currentGalLine;
    final line = GameScriptLine(
      id: id,
      title: '${nextNum.toString().padLeft(2, '0')} · 新分镜段落',
      bg: current?.bg ?? e.assets.scenes.firstOrNull?.artwork ?? 'assets/works/sea.png',
      ambient: current?.ambient ?? 'none',
      speaker: current?.speaker ?? e.assets.chars.firstOrNull?.name ?? '旁白',
      text: '在这里写下这一幕的对白或旁白内容。',
      sprites: [
        for (final sp in current?.sprites ?? const <GameStageSprite>[]) sp.copy(),
      ],
    );
    setState(() {
      if (current != null &&
          current.choices.isEmpty &&
          (current.nextLineId == null || current.nextLineId!.isEmpty)) {
        current.nextLineId = id;
      }
      e.assets.scriptLines.add(line);
      s.galStartAt(id);
    });
    widget.onMutate();
  }

  @override
  Widget build(BuildContext context) {
    final isStoryDesk =
        e.genre == GameGenrePreset.gal || e.genre == GameGenrePreset.custom;
    return LayoutBuilder(
      builder: (ctx, box) {
        final wide = box.maxWidth >= 860;
        if (isStoryDesk) {
          return _buildGalDesk(ctx, wide: wide);
        }
        return _buildBoardDesk(ctx, wide: wide);
      },
    );
  }

  /* ========================================================================
     Galgame / Custom Story Creative Desk
     ======================================================================== */

  Widget _buildGalDesk(BuildContext context, {required bool wide}) {
    final c = context.ui;
    final tint = NodeWorkshopPalette.projectTint(p, c);
    final line = s.currentGalLine;
    final ambProvider = line == null
        ? null
        : NodeWorkshopPalette.resolveImage(line.bg, widget.artwork);

    final mainCanvas = Stack(
      fit: StackFit.expand,
      children: [
        // Subtle blurred ambient stage halo (`desk-amb` from V5)
        if (ambProvider != null)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: Opacity(
                  opacity: c.dark ? 0.20 : 0.12,
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                    child: Image(
                      image: ResizeImage(ambProvider, width: 240),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              // Floating desk header row
              Row(
                spacing: 8,
                children: [
                  NodeTagPill(
                    label: e.genre.label,
                    color: tint,
                  ),
                  Expanded(
                    child: Text(
                      line?.title ?? p.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        15,
                        color: c.ink,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    size: UiBtnSize.small,
                    onTap: () => widget.onNavigate(NodeWorkshopPage.graph),
                    children: const [
                      UiGlyph(UiGlyphs.branch, size: 13),
                      Text('节点画布'),
                    ],
                  ),
                  if (wide)
                    UiIconBox(
                      glyph: _inspectorVisible
                          ? UiGlyphs.doubleRight
                          : UiGlyphs.panel,
                      tooltip: _inspectorVisible ? '收起检查器' : '展开检查器',
                      onTap: () =>
                          setState(() => _inspectorVisible = !_inspectorVisible),
                    ),
                ],
              ),

              // Live 5-Layer Stage Monitor
              Expanded(
                child: NodeLiveRuntimeSurface(
                  session: s,
                  artwork: widget.artwork,
                  onChanged: () {
                    setState(() {});
                    widget.onMutate();
                  },
                  onOpenWorldline: () =>
                      widget.onNavigate(NodeWorkshopPage.worldline),
                ),
              ),

              // Bottom Storyboard Filmstrip Reel
              _buildFilmstripReel(c, tint),
            ],
          ),
        ),
      ],
    );

    if (!wide || !_inspectorVisible) return mainCanvas;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: mainCanvas),
        VerticalDivider(width: 1, thickness: 1, color: c.line),
        SizedBox(
          width: 332,
          child: _buildGalInspector(c, tint, line),
        ),
      ],
    );
  }

  Widget _buildFilmstripReel(UiColors c, Color tint) {
    final lines = e.assets.scriptLines;
    return Container(
      height: 102,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: c.card.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border),
      ),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: lines.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final item = lines[i];
                final active = item.id == s.galLineId;
                final img = NodeWorkshopPalette.resolveImage(
                  item.bg,
                  widget.artwork,
                );
                return UiPressable(
                  key: ValueKey('filmstrip-${item.id}'),
                  onTap: () {
                    setState(() => s.galStartAt(item.id));
                    widget.onMutate();
                  },
                  builder: (_, hover) => Container(
                    width: 146,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: c.panel,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        width: active ? 2.0 : 1.0,
                        color: active
                            ? tint
                            : hover
                            ? c.strong
                            : c.line,
                      ),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (img != null)
                          Image(
                            image: img,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.35),
                                Colors.black.withValues(alpha: 0.78),
                              ],
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(7),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                spacing: 4,
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.id,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: UiText.mono(
                                        10,
                                        color: active ? tint : Colors.white70,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (item.choices.isNotEmpty)
                                    NodeTagPill(
                                      label: '${item.choices.length}支',
                                      color: tint,
                                    )
                                  else if (item.triggerQte)
                                    NodeTagPill(label: 'QTE', color: c.goldInk)
                                  else if (item.isEnding)
                                    NodeTagPill(label: '结局', color: c.ok),
                                ],
                              ),
                              Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.sans(
                                  11.5,
                                  color: Colors.white,
                                  weight: FontWeight.w600,
                                ),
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
          UiPressable(
            key: const Key('filmstrip-add-beat'),
            onTap: _addNewBeat,
            builder: (_, hover) => Container(
              width: 72,
              decoration: BoxDecoration(
                color: hover ? c.hover : c.panel,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.line),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 4,
                children: [
                  UiGlyph(UiGlyphs.plus, size: 16, color: c.goldInk),
                  Text('新段落', style: UiText.sans(11, color: c.muted)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGalInspector(
    UiColors c,
    Color tint,
    GameScriptLine? line,
  ) {
    return Container(
      color: c.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: UiSegmented<String>(
              values: const ['beat', 'stage'],
              selected: _inspectorTab,
              expand: true,
              labelOf: (v) => v == 'beat' ? '段落台本' : '演出调度',
              onChanged: (v) => setState(() => _inspectorTab = v),
              height: 30,
            ),
          ),
          Divider(height: 1, color: c.line),
          Expanded(
            child: line == null
                ? Center(
                    child: Text(
                      '暂无选中段落',
                      style: UiText.sans(13, color: c.muted),
                    ),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(14),
                    child: _inspectorTab == 'beat'
                        ? _buildBeatTab(c, line)
                        : _buildStageTab(c, line),
                  ),
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: UiBtn(
              tone: UiBtnTone.solid,
              expand: true,
              onTap: widget.onOpenPlay,
              children: const [
                UiGlyph(UiGlyphs.play, size: 14),
                Text('从这幕全屏试玩'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBeatTab(UiColors c, GameScriptLine line) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Text('段落标题', style: UiText.sans(11.5, color: c.muted)),
        StudioTextField(
          key: ValueKey('desk-title-${line.id}'),
          initialValue: line.title,
          onChanged: (v) {
            line.title = v;
            setState(() {});
            widget.onMutate();
          },
        ),
        Text('说话角色', style: UiText.sans(11.5, color: c.muted)),
        StudioTextField(
          key: ValueKey('desk-speaker-${line.id}'),
          initialValue: line.speaker,
          onChanged: (v) {
            line.speaker = v;
            setState(() {});
            widget.onMutate();
          },
        ),
        Text('对白正文', style: UiText.sans(11.5, color: c.muted)),
        StudioTextField(
          key: ValueKey('desk-text-${line.id}'),
          initialValue: line.text,
          minLines: 4,
          maxLines: 8,
          onChanged: (v) {
            line.text = v;
            setState(() {});
            widget.onMutate();
          },
        ),
        Row(
          children: [
            Text(
              '剧情走向与分支 (${line.choices.length})',
              style: UiText.sans(12, color: c.ink, weight: FontWeight.w600),
            ),
            const Spacer(),
            UiBtn(
              tone: UiBtnTone.ghost,
              size: UiBtnSize.small,
              onTap: () {
                setState(() {
                  line.choices.add(
                    GameScriptChoice(
                      label: '新选项 ${line.choices.length + 1}',
                      nextLineId: e.assets.scriptLines.first.id,
                      delta: {'affinity': 5},
                    ),
                  );
                });
                widget.onMutate();
              },
              children: const [UiGlyph(UiGlyphs.plus, size: 12), Text('加分支')],
            ),
          ],
        ),
        for (var i = 0; i < line.choices.length; i++)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.panel,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: StudioTextField(
                        key: ValueKey('choice-${line.id}-$i'),
                        initialValue: line.choices[i].label,
                        onChanged: (v) {
                          line.choices[i].label = v;
                          setState(() {});
                          widget.onMutate();
                        },
                      ),
                    ),
                    UiIconBox(
                      glyph: UiGlyphs.trash,
                      color: c.error,
                      tooltip: '删除选项',
                      onTap: () {
                        setState(() => line.choices.removeAt(i));
                        widget.onMutate();
                      },
                    ),
                  ],
                ),
                Row(
                  spacing: 6,
                  children: [
                    Flexible(
                      child: UiAnchoredMenu(
                        items: [
                          for (final target in e.assets.scriptLines)
                            UiMenuItem(
                              label: '${target.id} · ${target.title}',
                              glyph: target.id == line.choices[i].nextLineId
                                  ? UiGlyphs.check
                                  : UiGlyphs.arrowRight,
                              onTap: () {
                                setState(
                                  () => line.choices[i].nextLineId = target.id,
                                );
                                widget.onMutate();
                              },
                            ),
                        ],
                        trigger: (open) => UiBtn(
                          tone: UiBtnTone.ghost,
                          size: UiBtnSize.small,
                          onTap: open,
                          children: [
                            const UiGlyph(UiGlyphs.arrowRight, size: 11),
                            Flexible(
                              child: Text(
                                '跳转 ${e.assets.lineById(line.choices[i].nextLineId)?.title ?? line.choices[i].nextLineId}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (line.choices[i].reqText.isNotEmpty)
                      Expanded(
                        child: Text(
                          line.choices[i].reqText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.mono(10.5, color: c.muted),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildStageTab(UiColors c, GameScriptLine line) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text('场景底图', style: UiText.sans(12, color: c.ink, weight: FontWeight.w600)),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final sc in e.assets.scenes)
              UiBtn(
                tone: line.bg == sc.artwork ? UiBtnTone.solid : UiBtnTone.ghost,
                size: UiBtnSize.small,
                onTap: () {
                  setState(() {
                    line.bg = sc.artwork;
                    line.ambient = sc.ambient;
                    line.shader = sc.shader;
                  });
                  widget.onMutate();
                },
                children: [Text(sc.name)],
              ),
          ],
        ),
        Text('氛围粒子 (Z1)', style: UiText.sans(12, color: c.ink, weight: FontWeight.w600)),
        UiSegmented<String>(
          values: const ['none', 'rain', 'snow', 'embers'],
          selected: line.ambient,
          expand: true,
          labelOf: (v) => switch (v) {
            'rain' => '春雨',
            'snow' => '降雪',
            'embers' => '暖光',
            _ => '无',
          },
          onChanged: (v) {
            setState(() => line.ambient = v);
            widget.onMutate();
          },
          height: 28,
        ),
        Text('在场角色立绘 (6+1 槽位)', style: UiText.sans(12, color: c.ink, weight: FontWeight.w600)),
        for (final ch in e.assets.chars)
          _characterToggleRow(c, line, ch),
        UiBtn(
          tone: UiBtnTone.ghost,
          expand: true,
          onTap: () => widget.onNavigate(NodeWorkshopPage.stage),
          children: const [
            UiGlyph(UiGlyphs.layers, size: 13),
            Text('进入舞台与声场精调'),
          ],
        ),
      ],
    );
  }

  Widget _characterToggleRow(
    UiColors c,
    GameScriptLine line,
    GameCharacterAsset ch,
  ) {
    final existing =
        line.sprites.where((sp) => sp.charId == ch.charId).firstOrNull;
    final onStage = existing != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: onStage ? NodeWorkshopPalette.shellGoldBg(c) : c.panel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: onStage ? c.goldInk : c.line),
      ),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Text(
              '${ch.name} (${existing?.slot ?? ch.defaultSlot})',
              style: UiText.sans(12.5, color: c.ink, weight: FontWeight.w500),
            ),
          ),
          if (onStage)
            UiBtn(
              tone: existing.speaking ? UiBtnTone.solid : UiBtnTone.ghost,
              size: UiBtnSize.small,
              onTap: () {
                setState(() => existing.speaking = !existing.speaking);
                widget.onMutate();
              },
              children: const [Text('高亮')],
            ),
          UiBtn(
            tone: onStage ? UiBtnTone.ghost : UiBtnTone.solid,
            size: UiBtnSize.small,
            onTap: () {
              setState(() {
                if (onStage) {
                  line.sprites.removeWhere((sp) => sp.charId == ch.charId);
                } else {
                  line.sprites.add(
                    GameStageSprite(
                      slot: ch.defaultSlot,
                      charId: ch.charId,
                      speaking: true,
                    ),
                  );
                }
              });
              widget.onMutate();
            },
            children: [Text(onStage ? '下场' : '上台')],
          ),
        ],
      ),
    );
  }

  /* ========================================================================
     SLG / AVG / TRPG Live Board + Quick Tuning Inspector
     ======================================================================== */

  Widget _buildBoardDesk(BuildContext context, {required bool wide}) {
    final c = context.ui;
    final tint = NodeWorkshopPalette.projectTint(p, c);
    final board = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            spacing: 8,
            children: [
              NodeTagPill(label: e.genre.label, color: tint),
              Expanded(
                child: Text(
                  p.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(15, color: c.ink, weight: FontWeight.w600),
                ),
              ),
              UiBtn(
                tone: UiBtnTone.ghost,
                size: UiBtnSize.small,
                onTap: () => widget.onNavigate(NodeWorkshopPage.graph),
                children: const [UiGlyph(UiGlyphs.branch, size: 13), Text('节点画布')],
              ),
              UiBtn(
                tone: UiBtnTone.ghost,
                size: UiBtnSize.small,
                onTap: () => widget.onNavigate(NodeWorkshopPage.assetTables),
                children: const [UiGlyph(UiGlyphs.grid, size: 13), Text('数据与道具')],
              ),
            ],
          ),
          Expanded(
            child: NodeLiveRuntimeSurface(
              session: s,
              artwork: widget.artwork,
              onChanged: () {
                setState(() {});
                widget.onMutate();
              },
              onOpenWorldline: () =>
                  widget.onNavigate(NodeWorkshopPage.worldline),
            ),
          ),
        ],
      ),
    );

    if (!wide) return board;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: board),
        VerticalDivider(width: 1, thickness: 1, color: c.line),
        SizedBox(
          width: 320,
          child: Container(
            color: c.bg,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(
                  '实时数值调参',
                  style: UiText.sans(13.5, color: c.ink, weight: FontWeight.w600),
                ),
                _buildGenreTuningCard(c),
                Text(
                  '运行事件流 (${s.logs.length})',
                  style: UiText.sans(12.5, color: c.muted, weight: FontWeight.w600),
                ),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: c.card,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.border),
                    ),
                    child: s.logs.isEmpty
                        ? Center(
                            child: Text(
                              '等待操作事件',
                              style: UiText.sans(12, color: c.muted),
                            ),
                          )
                        : ListView.separated(
                            itemCount: s.logs.length,
                            separatorBuilder: (_, _) =>
                                Divider(height: 10, color: c.line),
                            itemBuilder: (_, i) {
                              final log = s.logs[i];
                              return Text(
                                '${log.timestamp}  ${log.text}',
                                style: UiText.mono(
                                  11,
                                  color: log.tone == 'ok'
                                      ? c.ok
                                      : log.tone == 'warn'
                                      ? c.warn
                                      : c.muted,
                                ),
                              );
                            },
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGenreTuningCard(UiColors c) {
    if (e.genre == GameGenrePreset.slg) {
      final table =
          e.assets.tables.where((t) => t.id == 'table:units').firstOrNull;
      return NodeSectionCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text('我方兵种 ATK（联动数据表）', style: UiText.sans(12, color: c.muted)),
            if (table != null)
              for (final row in table.rows)
                Row(
                  spacing: 6,
                  children: [
                    SizedBox(
                      width: 68,
                      child: Text(
                        row.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(11.5, color: c.ink),
                      ),
                    ),
                    Expanded(
                      child: UiSlider(
                        value: ((row.numValue.toDouble() - 5) / 25.0).clamp(0.0, 1.0),
                        divisions: 25,
                        onChanged: (t) {
                          setState(() {
                            row.numValue = (5 + t * 25).round();
                            s.syncFromAssetTables();
                          });
                          widget.onMutate();
                        },
                      ),
                    ),
                    Text(
                      '${row.numValue}',
                      style: UiText.mono(11.5, color: c.goldInk),
                    ),
                  ],
                ),
          ],
        ),
      );
    }

    if (e.genre == GameGenrePreset.avg) {
      return NodeSectionCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Row(
              children: [
                Text('隐藏目标频段', style: UiText.sans(12, color: c.muted)),
                const Spacer(),
                Text(
                  '${s.avgTargetMhz.toStringAsFixed(1)} MHz',
                  style: UiText.mono(12, color: c.goldInk),
                ),
              ],
            ),
            UiSlider(
              value: ((s.avgTargetMhz - 88.0) / 20.0).clamp(0.0, 1.0),
              divisions: 200,
              onChanged: (t) {
                setState(() => s.avgTargetMhz = 88.0 + t * 20.0);
                widget.onMutate();
              },
            ),
          ],
        ),
      );
    }

    // TRPG DC tuning
    return NodeSectionCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            children: [
              Text('检定目标难度 DC', style: UiText.sans(12, color: c.muted)),
              const Spacer(),
              Text('DC ${s.trpgDc}', style: UiText.mono(12, color: c.goldInk)),
            ],
          ),
          UiSlider(
            value: ((s.trpgDc - 6) / 16.0).clamp(0.0, 1.0),
            divisions: 16,
            onChanged: (t) {
              setState(() {
                s.trpgDc = (6 + t * 16).round();
                e.initialResources['dc'] = s.trpgDc;
              });
              widget.onMutate();
            },
          ),
        ],
      ),
    );
  }
}
