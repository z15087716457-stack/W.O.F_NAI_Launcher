import 'package:nai_launcher/core/utils/primary_activator.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_icons.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_controls.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_glyph.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_inputs.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_lib_controls.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_popover.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_text.dart';
import '../legacy_l10n.dart';
import 'explore_contract.dart';
import 'explore_format.dart';
import 'explore_page.dart';
import 'explore_parts.dart';
import 'explore_wall.dart';

/// 进化页签：当前进化线按代从新到旧排。
/// 当前代展开（左栏：本代父本可勾选留种/删除/加自定义 + 本代基因锁定/排除 │
/// 右栏：子代网格勾选培育下一代，未勾选自然淘汰），历史代默认折叠成一行
/// （有跨代选中项时亮紫标，点开父本只读但可勾选、调基因锁排与补抽子代）。
class ExploreEvolutionBody extends StatefulWidget {
  const ExploreEvolutionBody({super.key});

  @override
  State<ExploreEvolutionBody> createState() => _ExploreEvolutionBodyState();
}

class _ExploreEvolutionBodyState extends State<ExploreEvolutionBody> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final scope = ExploreScope.of(context);
    final ctrl = scope.controller;
    final run = scope.data.run!;
    final line = run.lines.where((e) => e.id == ctrl.lineId).firstOrNull;
    if (line == null) {
      return Center(
        key: const Key('explore-evo-empty'),
        child: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.evoBg,
                  shape: BoxShape.circle,
                ),
                child: UiGlyph(UiGlyphs.evo, size: 26, color: c.evo),
              ),
              Text(
                l.legacy.explore_evoEmptyTitle,
                style: UiText.sans(15, weight: FontWeight.w700, color: c.ink),
              ),
              Text(
                l.legacy.explore_evoEmptyBody,
                textAlign: TextAlign.center,
                style: UiText.sans(12.5, color: c.muted, height: 1.6),
              ),
              const SizedBox(height: 2),
              UiBtn(
                key: const Key('explore-evo-go-pick'),
                onTap: () {
                  ctrl.setTab(ExploreTab.candidates);
                  ctrl.setSelecting(true);
                },
                children: [Text(l.legacy.explore_evoGoPick)],
              ),
            ],
          ),
        ),
      );
    }
    final gens = line.generations.reversed.toList();
    return KeyedSubtree(
      key: const Key('explore-evo'),
      child: Scrollbar(
        controller: _scroll,
        child: ListView(
          key: PageStorageKey('explore-evo-${run.id}-${line.id}'),
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(14, 14, 14, ctrl.selecting ? 84 : 18),
          children: [
            for (final (i, g) in gens.indexed) ...[
              if (i > 0) const SizedBox(height: 12),
              i == 0
                  ? _CurrentGen(
                      key: ValueKey('${line.id}-${g.number}'),
                      line: line,
                      gen: g,
                    )
                  : _OldGen(
                      key: ValueKey('${line.id}-${g.number}'),
                      line: line,
                      gen: g,
                    ),
            ],
          ],
        ),
      ),
    );
  }
}

bool _isLineBusy(ExploreScope scope, ExploreLine line) {
  final p = scope.data.run?.progress;
  final lineBusy =
      p != null &&
      (p.lineId == line.id || (p.lineId == null && p.lineName == line.name));
  final phase = scope.data.generate.phase;
  return lineBusy ||
      phase == ExploreGeneratePhase.running ||
      phase == ExploreGeneratePhase.busy;
}

String _summary(BuildContext context, ExploreGeneration g) {
  final l = context.l10n;
  final kids = g.childKeys.length;
  if (g.fromGeneration == null) {
    return l.legacy.explore_genFirst(
      g.picked > 0 ? g.picked : g.parents.length,
      kids,
    );
  }
  return [
    if (g.picked > 0)
      l.legacy.explore_genFrom(
        g.parents.length,
        kids,
        g.fromGeneration!,
        g.picked,
      )
    else
      l.legacy.explore_genParentsKids(g.parents.length, kids),
    if (g.retainedCount > 0) l.legacy.explore_genRetained(g.retainedCount),
    if (g.crossGenCount > 0) l.legacy.explore_genCrossAdded(g.crossGenCount),
  ].join(' · ');
}

/// 代卡外框（原型 `.gen`）：圆角 12、描边、抬起底，内容按圆角裁。
/// 折叠态直接改用 panel 底色，避免整块 Opacity saveLayer 离屏合成。
class _GenFrame extends StatelessWidget {
  const _GenFrame({required this.children, this.dim = false});
  final List<Widget> children;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      clipBehavior: Clip.antiAlias,
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(12),
      ),
      decoration: BoxDecoration(
        color: dim ? c.panel : c.raised,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

/// 进化节奏三段切换（发散 / 均衡 / 收口）。
class _ModeSeg extends StatelessWidget {
  const _ModeSeg({
    required this.value,
    required this.onChanged,
    this.keyPrefix = 'explore-mode',
  });
  final ExploreEvolutionMode value;
  final ValueChanged<ExploreEvolutionMode>? onChanged;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final enabled = onChanged != null;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: c.control,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 2,
        children: [
          for (final mode in ExploreEvolutionMode.values)
            Tooltip(
              message: ExploreFormat.modeTip(l, mode),
              child: UiPressable(
                key: Key('$keyPrefix-${mode.name}'),
                onTap: !enabled || mode == value ? null : () => onChanged!(mode),
                builder: (context, hover) {
                  final on = mode == value;
                  return Container(
                    height: 26,
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: on ? (c.dark ? c.hover : c.raised) : null,
                      borderRadius: BorderRadius.circular(5),
                      boxShadow: on && !c.dark
                          ? const [
                              BoxShadow(
                                color: Color(0x14000000),
                                blurRadius: 2,
                                offset: Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(
                      ExploreFormat.modeLabel(l, mode),
                      style: UiText.sans(
                        12,
                        weight: on ? FontWeight.w600 : FontWeight.w500,
                        color: !enabled
                            ? c.faint
                            : (on ? c.evo : (hover ? c.ink : c.muted)),
                      ),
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

class _CurrentGen extends StatefulWidget {
  const _CurrentGen({super.key, required this.line, required this.gen});
  final ExploreLine line;
  final ExploreGeneration gen;

  @override
  State<_CurrentGen> createState() => _CurrentGenState();
}

class _CurrentGenState extends State<_CurrentGen> {
  var _mode = ExploreEvolutionMode.balanced;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => _frame(box.maxWidth),
    );
  }

  Widget _frame(double width) {
    final c = context.ui;
    final l = context.l10n;
    final scope = ExploreScope.of(context);
    final ctrl = scope.controller;
    final a = scope.actions;
    final g = widget.gen;
    final line = widget.line;
    final busy = _isLineBusy(scope, line);
    const count = 1;
    final lineChildKeySet = {
      for (final gen in line.generations) ...gen.childKeys,
    };
    final currentChildKeySet = g.childKeys.toSet();
    final pickedKids = [
      for (final k in ctrl.selected)
        if (lineChildKeySet.contains(k)) k,
    ];
    final historyPickedKids = [
      for (final k in pickedKids)
        if (!currentChildKeySet.contains(k)) k,
    ];
    final currentParentIdSet = {for (final p in g.parents) p.id};
    final retainedParents = [
      for (final gen in line.generations)
        for (final p in gen.parents)
          if (ctrl.retainedParentIds.contains(p.id)) p.id,
    ];
    final historyRetainedParents = [
      for (final pid in retainedParents)
        if (!currentParentIdSet.contains(pid)) pid,
    ];
    final historyTotal =
        historyPickedKids.length + historyRetainedParents.length;
    final totalBreed = pickedKids.length + retainedParents.length;
    final stacked = width < 720;
    final canUndoGen =
        g.number > 1 &&
        g.childKeys.isEmpty &&
        !busy &&
        a.onUndoGeneration != null;
    final headerStacked = width < (canUndoGen ? 860 : 760);

    final genLabel = g.childKeys.isEmpty
        ? l.legacy.explore_generateFirstChildren(count)
        : l.legacy.explore_generateChildren(count);

    final actionWidgets = <Widget>[
      if (canUndoGen)
        UiBtn(
          key: const Key('explore-undo-gen'),
          tone: UiBtnTone.ghost,
          tooltip: l.legacy.explore_undoGenerationTip,
          onTap: () => a.onUndoGeneration!(line.id),
          children: [
            const UiGlyph(UiGlyphs.undo, size: 13),
            Text(l.legacy.explore_undoGeneration),
          ],
        ),
      _ModeSeg(
        value: _mode,
        onChanged: busy ? null : (m) => setState(() => _mode = m),
      ),
      UiBtn(
        key: const Key('explore-generate-children'),
        tone: UiBtnTone.evo,
        onTap: busy ? null : () => a.onGenerateChildren(line.id, _mode),
        children: [
          UiGlyph(UiGlyphs.play, size: 12, filled: true, color: c.onEvo),
          Text(genLabel),
        ],
      ),
    ];

    final header = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: headerStacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Row(
                  spacing: 10,
                  children: [
                    ExploreGenTag(l.legacy.explore_gen(g.number)),
                    Text(
                      l.legacy.explore_current,
                      style: UiText.sans(
                        14,
                        weight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        _summary(context, g),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(12, color: c.muted),
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actionWidgets,
                ),
              ],
            )
          : Row(
              spacing: 8,
              children: [
                ExploreGenTag(l.legacy.explore_gen(g.number)),
                Text(
                  l.legacy.explore_current,
                  style: UiText.sans(14, weight: FontWeight.w700, color: c.ink),
                ),
                Expanded(
                  child: Text(
                    _summary(context, g),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(12, color: c.muted),
                  ),
                ),
                ...actionWidgets,
              ],
            ),
    );

    final leftColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Parents(
          lineId: line.id,
          gen: g,
          editable: !busy,
          selectable: g.childKeys.isNotEmpty && !busy,
        ),
        _GenePool(
          lineId: line.id,
          gen: g,
          editable: !busy && a.onSetGeneState != null,
        ),
      ],
    );

    final canPromote = historyTotal > 0 && a.onPromoteToCurrentGen != null;
    final promoteBtn = canPromote
        ? UiBtn(
            key: const Key('explore-promote-current'),
            size: UiBtnSize.small,
            onTap: busy
                ? null
                : () {
                    a.onPromoteToCurrentGen!(
                      line.id,
                      historyPickedKids,
                      historyRetainedParents,
                    );
                    ctrl.removeSelected(historyPickedKids);
                    ctrl.removeRetainedParents(historyRetainedParents);
                  },
            children: [
              const UiGlyph(UiGlyphs.plus, size: 12),
              Text(l.legacy.explore_promoteToCurrent(g.number)),
            ],
          )
        : null;
    final breedBtn = UiBtn(
      key: const Key('explore-breed'),
      tone: UiBtnTone.evo,
      size: UiBtnSize.small,
      onTap: totalBreed == 0 || g.childKeys.isEmpty || busy
          ? null
          : () {
              a.onBreed(line.id, pickedKids, retainedParents);
              ctrl.setSelecting(false);
              ctrl.clearRetainedParents();
            },
      children: [
        UiGlyph(UiGlyphs.branch, size: 13, color: c.onEvo),
        Text(l.legacy.explore_breed(totalBreed, g.number + 1)),
      ],
    );
    final pickedLabel = historyTotal > 0
        ? l.legacy.explore_pickedWithHistory(totalBreed, historyTotal)
        : l.legacy.explore_pickedN(totalBreed);
    final breedBarStacked = canPromote && width < 980;

    final kidsSection = Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          if (breedBarStacked)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    ExploreSect(l.legacy.explore_children(g.childKeys.length)),
                    const Spacer(),
                    Text(
                      pickedLabel,
                      style: UiText.sans(12, color: c.muted),
                    ),
                    UiIconBox(
                      key: const Key('explore-evo-clear-picked'),
                      glyph: UiGlyphs.close,
                      size: 22,
                      glyphSize: 12,
                      tooltip: l.legacy.explore_selectExit,
                      onTap: () {
                        ctrl.setSelecting(false);
                        ctrl.clearRetainedParents();
                      },
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: [promoteBtn!, breedBtn],
                ),
              ],
            )
          else
            Row(
              spacing: 8,
              children: [
                ExploreSect(l.legacy.explore_children(g.childKeys.length)),
                if (totalBreed > 0) ...[
                  const Spacer(),
                  Text(pickedLabel, style: UiText.sans(12, color: c.muted)),
                  UiIconBox(
                    key: const Key('explore-evo-clear-picked'),
                    glyph: UiGlyphs.close,
                    size: 22,
                    glyphSize: 12,
                    tooltip: l.legacy.explore_selectExit,
                    onTap: () {
                      ctrl.setSelecting(false);
                      ctrl.clearRetainedParents();
                    },
                  ),
                ] else if (g.childKeys.isNotEmpty)
                  Expanded(
                    child: Text(
                      l.legacy.explore_breedHint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: UiText.sans(12, color: c.faint),
                    ),
                  )
                else
                  const Spacer(),
                ?promoteBtn,
                breedBtn,
              ],
            ),
          if (g.childKeys.isEmpty)
            Container(
              height: 160,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.panel,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 10,
                children: [
                  Text(
                    l.legacy.explore_noChildren,
                    textAlign: TextAlign.center,
                    style: UiText.sans(12.5, color: c.muted),
                  ),
                  UiBtn(
                    key: const Key('explore-generate-children-empty'),
                    tone: UiBtnTone.evo,
                    onTap: busy
                        ? null
                        : () => a.onGenerateChildren(line.id, _mode),
                    children: [
                      UiGlyph(
                        UiGlyphs.play,
                        size: 12,
                        filled: true,
                        color: c.onEvo,
                      ),
                      Text(genLabel),
                    ],
                  ),
                ],
              ),
            )
          else
            _Kids(
              keys: g.childKeys,
              width: stacked ? width - 24 : _kidsWidth(width),
              selectable: true,
            ),
        ],
      ),
    );

    return _GenFrame(
      children: [
        header,
        if (stacked) ...[
          Container(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.line)),
            ),
            child: leftColumn,
          ),
          kidsSection,
        ] else
          Stack(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 270,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
                      child: leftColumn,
                    ),
                  ),
                  const SizedBox(width: 1),
                  Expanded(child: kidsSection),
                ],
              ),
              Positioned(
                left: 270,
                top: 0,
                bottom: 0,
                width: 1,
                child: ColoredBox(color: c.line),
              ),
            ],
          ),
      ],
    );
  }
}

/// 本代父本列表：缩略图 36 × 52 + 画师串；
/// 当前代支持勾选留种到下一代、悬停移除单个父本、原地加自定义父本。
class _Parents extends StatefulWidget {
  const _Parents({
    required this.gen,
    this.lineId,
    this.editable = false,
    this.selectable = false,
  });
  final ExploreGeneration gen;
  final String? lineId;
  final bool editable;
  final bool selectable;

  @override
  State<_Parents> createState() => _ParentsState();
}

class _ParentsState extends State<_Parents> {
  var _adding = false;
  var _draft = '';

  void _commit(ExploreActions a, [String? raw]) {
    final text = (raw ?? _draft).trim();
    setState(() {
      _adding = false;
      _draft = '';
    });
    if (text.isNotEmpty && widget.lineId != null) {
      a.onAddCustomParent?.call(widget.lineId!, text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final scope = ExploreScope.of(context);
    final ctrl = scope.controller;
    final a = scope.actions;
    final parents = widget.gen.parents;
    final canRemove =
        widget.editable &&
        widget.lineId != null &&
        parents.length > 1 &&
        a.onRemoveParent != null;
    final canAdd =
        widget.editable &&
        widget.lineId != null &&
        a.onAddCustomParent != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
          child: ExploreSect(l.legacy.explore_parentsCount(parents.length)),
        ),
        for (final p in parents)
          _ParentRow(
            key: Key('explore-parent-${p.id}'),
            parent: p,
            retained: widget.selectable && ctrl.retainedParentIds.contains(p.id),
            selectable: widget.selectable,
            canRemove: canRemove,
            onFocus: p.candidateKey == null
                ? null
                : () => ctrl.focus(p.candidateKey!),
            onToggleRetain: () => ctrl.toggleRetainParent(p.id),
            onRemove: () {
              if (ctrl.retainedParentIds.contains(p.id)) {
                ctrl.toggleRetainParent(p.id);
              }
              a.onRemoveParent!(widget.lineId!, p.id);
            },
          ),
        if (canAdd)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
            child: _adding
                ? Row(
                    spacing: 4,
                    children: [
                      Expanded(
                        child: UiTextInput(
                          key: const Key('explore-add-parent-input'),
                          value: _draft,
                          autofocus: true,
                          height: 30,
                          hint: l.legacy.explore_customHint,
                          style: UiText.mono(11.5, color: c.ink),
                          onChanged: (v) => setState(() => _draft = v),
                          onSubmitted: (v) {
                            if (!_adding) return;
                            _commit(a, v);
                          },
                        ),
                      ),
                      UiIconBox(
                        key: const Key('explore-add-parent-confirm'),
                        glyph: UiGlyphs.check,
                        size: 26,
                        glyphSize: 13,
                        color: _draft.trim().isNotEmpty ? c.evo : c.faint,
                        tooltip: l.legacy.explore_done,
                        onTap: _draft.trim().isNotEmpty
                            ? () => _commit(a)
                            : null,
                      ),
                      UiIconBox(
                        key: const Key('explore-add-parent-cancel'),
                        glyph: UiGlyphs.close,
                        size: 26,
                        glyphSize: 13,
                        tooltip: l.legacy.explore_cancel,
                        onTap: () => setState(() {
                          _adding = false;
                          _draft = '';
                        }),
                      ),
                    ],
                  )
                : UiPressable(
                    key: const Key('explore-add-parent-inline'),
                    onTap: () => setState(() => _adding = true),
                    builder: (context, hover) => Container(
                      height: 28,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: hover ? c.hover : null,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        spacing: 5,
                        children: [
                          UiGlyph(UiGlyphs.plus, size: 12, color: c.muted),
                          Text(
                            l.legacy.explore_addParentInline,
                            style: UiText.sans(11.5, color: c.muted),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
      ],
    );
  }
}

/// 单个父本行：独立追踪鼠标悬停，确保自定义父本（无候选图可点聚焦）悬停也能显示移除按钮。
class _ParentRow extends StatefulWidget {
  const _ParentRow({
    super.key,
    required this.parent,
    required this.retained,
    required this.selectable,
    required this.canRemove,
    required this.onFocus,
    required this.onToggleRetain,
    required this.onRemove,
  });

  final ExploreParent parent;
  final bool retained;
  final bool selectable;
  final bool canRemove;
  final VoidCallback? onFocus;
  final VoidCallback onToggleRetain;
  final VoidCallback onRemove;

  @override
  State<_ParentRow> createState() => _ParentRowState();
}

class _ParentRowState extends State<_ParentRow> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final p = widget.parent;
    return MouseRegion(
      cursor: widget.onFocus != null
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onFocus,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: widget.retained
                ? c.evoBg
                : (_hover && (widget.onFocus != null || widget.canRemove)
                      ? c.hover
                      : null),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            spacing: 8,
            children: [
              if (widget.selectable)
                Tooltip(
                  message: l.legacy.explore_retainParentTip,
                  child: _KidCheck(
                    key: Key('explore-parent-retain-${p.id}'),
                    on: widget.retained,
                    onSurface: true,
                    onTap: widget.onToggleRetain,
                  ),
                ),
              SizedBox(
                width: 34,
                height: 48,
                child: p.image == null
                    ? Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: c.control,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: UiGlyph(
                          UiGlyphs.pencil,
                          size: 13,
                          color: c.faint,
                        ),
                      )
                    : ExploreImage(
                        p.image,
                        radius: 5,
                        cacheWidth: 96,
                        cacheHeight: 128,
                      ),
              ),
              Expanded(
                child: ExploreArtistsText(p.atoms, maxLines: 2, size: 12),
              ),
              if (widget.canRemove && _hover)
                UiIconBox(
                  key: Key('explore-parent-remove-${p.id}'),
                  glyph: UiGlyphs.close,
                  size: 22,
                  glyphSize: 12,
                  tooltip: l.legacy.explore_remove,
                  onTap: widget.onRemove,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 本代基因统计与锁排面板：一眼看清基因收敛频次，点击切换 普通 → 锁定🔒 → 排除🚫。
class _GenePool extends StatelessWidget {
  const _GenePool({
    required this.lineId,
    required this.gen,
    required this.editable,
    this.generationId,
    this.poolKey = const Key('explore-gene-pool'),
    this.keyPrefix = 'explore-gene',
  });
  final String lineId;
  final ExploreGeneration gen;
  final bool editable;
  final String? generationId;
  final Key poolKey;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final a = ExploreScope.of(context).actions;
    final total = gen.parents.length;
    final counts = <String, int>{};
    final labels = <String, String>{};
    final order = <String>[];
    for (final parent in gen.parents) {
      final seenInParent = <String>{};
      for (final atom in parent.atoms) {
        final key = atom.geneKey;
        if (key.isEmpty) continue;
        labels.putIfAbsent(key, () => atom.text);
        if (seenInParent.add(key)) {
          if (!counts.containsKey(key)) order.add(key);
          counts[key] = (counts[key] ?? 0) + 1;
        }
      }
    }
    for (final key in gen.excludedGenes) {
      if (key.isEmpty) continue;
      if (!counts.containsKey(key)) {
        counts[key] = 0;
        labels[key] = ExploreAtom.parse(key).text;
        order.add(key);
      }
    }
    if (order.isEmpty) return const SizedBox.shrink();

    ExploreGeneState stateOf(String key) {
      if (gen.pinnedGenes.contains(key)) return ExploreGeneState.pinned;
      if (gen.excludedGenes.contains(key)) return ExploreGeneState.excluded;
      return ExploreGeneState.normal;
    }

    ExploreGeneState nextState(ExploreGeneState cur) => switch (cur) {
      ExploreGeneState.normal => ExploreGeneState.pinned,
      ExploreGeneState.pinned => ExploreGeneState.excluded,
      ExploreGeneState.excluded => ExploreGeneState.normal,
    };

    final sorted = [...order]
      ..sort((x, y) {
        int rank(ExploreGeneState s) => switch (s) {
          ExploreGeneState.pinned => 0,
          ExploreGeneState.normal => 1,
          ExploreGeneState.excluded => 2,
        };
        final r = rank(stateOf(x)).compareTo(rank(stateOf(y)));
        if (r != 0) return r;
        final cnt = (counts[y] ?? 0).compareTo(counts[x] ?? 0);
        if (cnt != 0) return cnt;
        return order.indexOf(x).compareTo(order.indexOf(y));
      });

    return Container(
      key: poolKey,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 2),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          ExploreSect(
            l.legacy.explore_genesTitle,
            trailing: Text(
              l.legacy.explore_genesHint,
              style: UiText.sans(10.5, color: c.faint),
            ),
          ),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final key in sorted)
                (() {
                  final st = stateOf(key);
                  final count = counts[key] ?? 0;
                  final converged =
                      st == ExploreGeneState.normal &&
                      total >= 2 &&
                      count == total;
                  final tip = switch (st) {
                    ExploreGeneState.pinned => l.legacy.explore_genePinnedTip,
                    ExploreGeneState.excluded =>
                      l.legacy.explore_geneExcludedTip,
                    ExploreGeneState.normal => l.legacy.explore_geneNormalTip(
                      count,
                      total,
                    ),
                  };
                  final bg = switch (st) {
                    ExploreGeneState.pinned => c.evoBg,
                    ExploreGeneState.excluded => c.error.withValues(alpha: .08),
                    ExploreGeneState.normal =>
                      converged ? c.evoBg.withValues(alpha: .55) : c.control,
                  };
                  final borderColor = switch (st) {
                    ExploreGeneState.pinned => c.evo.withValues(alpha: .5),
                    ExploreGeneState.excluded => c.error.withValues(alpha: .35),
                    ExploreGeneState.normal =>
                      converged ? c.evo.withValues(alpha: .25) : null,
                  };
                  final ink = switch (st) {
                    ExploreGeneState.pinned => c.evo,
                    ExploreGeneState.excluded => c.error.withValues(alpha: .8),
                    ExploreGeneState.normal => converged ? c.evo : c.ink,
                  };
                  return Tooltip(
                    message: tip,
                    child: UiPressable(
                      key: Key('$keyPrefix-$key'),
                      onTap: !editable
                          ? null
                          : () => a.onSetGeneState!(
                              lineId,
                              key,
                              nextState(st),
                              generationId: generationId,
                            ),
                      builder: (context, hover) => Container(
                        height: 22,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: hover && editable
                              ? Color.alphaBlend(
                                  c.ink.withValues(alpha: .06),
                                  bg,
                                )
                              : bg,
                          border: borderColor == null
                              ? null
                              : Border.all(color: borderColor),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 4,
                          children: [
                            if (st == ExploreGeneState.pinned)
                              UiGlyph(UiGlyphs.lock, size: 10.5, color: ink)
                            else if (st == ExploreGeneState.excluded)
                              UiGlyph(UiGlyphs.ban, size: 10.5, color: ink),
                            Flexible(
                              child: Text(
                                labels[key] ?? key,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    UiText.sans(
                                      11,
                                      weight: st == ExploreGeneState.pinned ||
                                              converged
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: ink,
                                      height: 1.1,
                                    ).copyWith(
                                      decoration:
                                          st == ExploreGeneState.excluded
                                          ? TextDecoration.lineThrough
                                          : null,
                                      decorationColor: ink,
                                    ),
                              ),
                            ),
                            if (total >= 2 && count > 0)
                              Text(
                                '$count/$total',
                                style: UiText.mono(
                                  10,
                                  color: st == ExploreGeneState.pinned
                                      ? c.evo.withValues(alpha: .85)
                                      : c.faint,
                                  height: 1.1,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                })(),
            ],
          ),
        ],
      ),
    );
  }
}

/// 子代网格（原型 `.kids`）：列距 8 行距 10；勾选圈常显，左下角来源角标，1 行画师串。
class _Kids extends StatelessWidget {
  const _Kids({
    required this.keys,
    required this.width,
    this.selectable = false,
  });
  final List<String> keys;
  final double width;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final ctrl = ExploreScope.of(context).controller;
    final minCard = width < 460 ? 96.0 : 72.0;
    final cols = math.max(1, ((width + 8) / (minCard + 8)).floor());
    final w = math.max(1.0, ((width - 8 * (cols - 1)) / cols).floorToDouble());
    return Wrap(
      spacing: 8,
      runSpacing: 10,
      children: [
        for (final k in keys)
          if (ctrl.candidateByKey(k) case final x?)
            SizedBox(
              width: w,
              child: _Kid(
                key: ValueKey(k),
                candidate: x,
                selectable: selectable,
              ),
            ),
      ],
    );
  }
}

/// 代卡里子代区的宽：卡宽 − 父本列 270 − 边线 1 − 左右内边距 24。
double _kidsWidth(double card) => math.max(120, card - 270 - 1 - 24);

class _Kid extends StatefulWidget {
  const _Kid({super.key, required this.candidate, required this.selectable});
  final ExploreCandidate candidate;
  final bool selectable;

  @override
  State<_Kid> createState() => _KidState();
}

class _KidState extends State<_Kid> with ExploreQuickOpen {
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final scope = ExploreScope.of(context);
    final ctrl = scope.controller;
    final x = widget.candidate;
    final selected = ctrl.selectedSet.contains(x.key);
    final focused = ctrl.focusKey == x.key;
    final img = switch (x.state) {
      ExploreCandidateState.done => ExploreImage(x.thumb ?? x.image),
      ExploreCandidateState.running => const Center(child: UiSpinner(size: 18)),
      ExploreCandidateState.failed => Tooltip(
        message: x.error ?? l.legacy.explore_failed,
        child: Center(child: UiGlyph(UiGlyphs.alert, size: 18, color: c.error)),
      ),
      ExploreCandidateState.pending => Center(
        child: UiGlyph(UiGlyphs.dice, size: 18, color: c.faint),
      ),
    };
    return RepaintBoundary(
      child: GestureDetector(
        key: Key('explore-kid-${x.key}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          final hw = HardwareKeyboard.instance;
          if (widget.selectable &&
              x.done &&
              (ctrl.selecting || hw.isPrimaryOrWindowsMetaPressed)) {
            ctrl.toggleSelect(x.key);
          } else if (widget.selectable && x.done && hw.isShiftPressed) {
            ctrl.selectRange(x.key);
          } else {
            quickTap(ctrl, x.key);
          }
        },
        onSecondaryTapUp: x.done
            ? (d) => ctrl.openMenu(
                UiPopoverAnchor(d.globalPosition),
                exploreCandidateMenu(context, x),
              )
            : x.state == ExploreCandidateState.failed
            ? (d) => ctrl.openMenu(
                UiPopoverAnchor(d.globalPosition),
                exploreFailedCandidateMenu(context, x),
              )
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            AspectRatio(
              aspectRatio: x.aspect,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: ColoredBox(
                        color: c.control,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            img,
                            if (selected)
                              ColoredBox(color: c.evo.withValues(alpha: .16)),
                            if (widget.selectable && x.done)
                              Positioned(
                                top: 5,
                                left: 5,
                                child: _KidCheck(
                                  key: Key('explore-kid-check-${x.key}'),
                                  on: selected,
                                  onTap: () => ctrl.toggleSelect(x.key),
                                ),
                              ),
                            if (x.favorite)
                              Positioned(
                                top: 5,
                                right: 5,
                                child: Container(
                                  width: 20,
                                  height: 20,
                                  alignment: Alignment.center,
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    StudioIcons.galleryHeartFilled,
                                    size: 11,
                                    color: c.fav,
                                  ),
                                ),
                              ),
                            if (x.op != null)
                              Positioned(
                                left: 5,
                                bottom: 5,
                                child: ExploreOpBadge(x.op!),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (selected || focused)
                    Positioned(
                      left: -3,
                      top: -3,
                      right: -3,
                      bottom: -3,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: selected ? c.evo : c.accent,
                              width: 2,
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            ExploreArtistsText(
              x.atoms,
              maxLines: 1,
              size: 11,
              empty: x.done ? l.legacy.explore_noArtists : '',
            ),
          ],
        ),
      ),
    );
  }
}

/// 子代 / 父本留种勾选（20 圆，勾上紫色）。
/// [onSurface] 用于普通卡片底色（如父本行），浅色模式下用描边空心圆而非白边灰底。
class _KidCheck extends StatelessWidget {
  const _KidCheck({
    super.key,
    required this.on,
    required this.onTap,
    this.onSurface = false,
  });
  final bool on;
  final VoidCallback onTap;
  final bool onSurface;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return UiPressable(
      onTap: onTap,
      builder: (context, hover) => Container(
        width: 20,
        height: 20,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on
              ? c.evo
              : onSurface
              ? (hover ? c.hover : Colors.transparent)
              : Colors.black.withValues(alpha: hover ? .4 : .25),
          shape: BoxShape.circle,
          border: Border.all(
            color: on
                ? c.evo
                : onSurface
                ? (hover ? c.evo : c.strong)
                : Colors.white,
            width: onSurface && !on ? 1.5 : 2,
          ),
        ),
        child: on
            ? UiGlyph(UiGlyphs.check, size: 11, strokeWidth: 3, color: c.onEvo)
            : null,
      ),
    );
  }
}

/// 历史代：默认折叠成一行（有跨代勾选项时亮紫标提醒）；点开后父本只读但可勾选、
/// 可调基因锁排并补抽子代，也能直接勾选子代/老父本补进当前代或并入下一代培育。
class _OldGen extends StatefulWidget {
  const _OldGen({super.key, required this.line, required this.gen});
  final ExploreLine line;
  final ExploreGeneration gen;

  @override
  State<_OldGen> createState() => _OldGenState();
}

class _OldGenState extends State<_OldGen> {
  var _open = false;
  var _mode = ExploreEvolutionMode.balanced;

  @override
  Widget build(BuildContext context) {
    final ctrl = ExploreScope.of(context).controller;
    final g = widget.gen;
    final thumbs = [
      for (final k in g.childKeys.take(8))
        if (ctrl.candidateByKey(k) case final x?) x,
    ];
    return LayoutBuilder(
      builder: (context, box) => _frame(box.maxWidth, thumbs),
    );
  }

  Widget _frame(double width, List<ExploreCandidate> thumbs) {
    final c = context.ui;
    final l = context.l10n;
    final scope = ExploreScope.of(context);
    final ctrl = scope.controller;
    final a = scope.actions;
    final line = widget.line;
    final g = widget.gen;
    final busy = _isLineBusy(scope, line);
    const count = 1;
    final genId = g.id.isEmpty ? null : g.id;
    final stacked = width < 720;
    final kidsHeaderStacked = width < 920;

    final genChildSet = g.childKeys.toSet();
    final genPickedKids = [
      for (final k in ctrl.selected)
        if (genChildSet.contains(k)) k,
    ];
    final genRetainedParents = [
      for (final p in g.parents)
        if (ctrl.retainedParentIds.contains(p.id)) p.id,
    ];
    final genPickedTotal = genPickedKids.length + genRetainedParents.length;

    final supplementControls = <Widget>[
      _ModeSeg(
        value: _mode,
        keyPrefix: 'explore-gen-${g.number}-mode',
        onChanged: busy ? null : (m) => setState(() => _mode = m),
      ),
      UiBtn(
        key: Key('explore-gen-${g.number}-generate'),
        tone: UiBtnTone.evo,
        size: UiBtnSize.small,
        onTap: busy
            ? null
            : () => a.onGenerateChildren(
                line.id,
                _mode,
                generationId: genId,
              ),
        children: [
          UiGlyph(UiGlyphs.play, size: 11, filled: true, color: c.onEvo),
          Text(l.legacy.explore_supplementChildren(count)),
        ],
      ),
    ];

    final leftColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Parents(
          lineId: line.id,
          gen: g,
          editable: false,
          selectable: !busy,
        ),
        _GenePool(
          lineId: line.id,
          gen: g,
          editable: !busy && a.onSetGeneState != null,
          generationId: genId,
          poolKey: Key('explore-gen-${g.number}-gene-pool'),
          keyPrefix: 'explore-gen-${g.number}-gene',
        ),
      ],
    );

    final kidsBody = Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          if (kidsHeaderStacked)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                ExploreSect(l.legacy.explore_children(g.childKeys.length)),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: supplementControls,
                ),
              ],
            )
          else
            Row(
              spacing: 8,
              children: [
                ExploreSect(l.legacy.explore_children(g.childKeys.length)),
                const Spacer(),
                ...supplementControls,
              ],
            ),
          if (genPickedTotal > 0 && a.onPromoteToCurrentGen != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: c.evoBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                spacing: 8,
                children: [
                  Text(
                    l.legacy.explore_pickedN(genPickedTotal),
                    style: UiText.sans(
                      12,
                      weight: FontWeight.w600,
                      color: c.evo,
                    ),
                  ),
                  const Spacer(),
                  UiIconBox(
                    key: Key('explore-gen-${g.number}-clear-picked'),
                    glyph: UiGlyphs.close,
                    size: 22,
                    glyphSize: 12,
                    tooltip: l.legacy.explore_selectExit,
                    onTap: () {
                      ctrl.removeSelected(genPickedKids);
                      ctrl.removeRetainedParents(genRetainedParents);
                    },
                  ),
                  UiBtn(
                    key: Key('explore-gen-${g.number}-promote'),
                    tone: UiBtnTone.evo,
                    size: UiBtnSize.small,
                    onTap: busy
                        ? null
                        : () {
                            a.onPromoteToCurrentGen!(
                              line.id,
                              genPickedKids,
                              genRetainedParents,
                            );
                            ctrl.removeSelected(genPickedKids);
                            ctrl.removeRetainedParents(genRetainedParents);
                          },
                    children: [
                      UiGlyph(UiGlyphs.plus, size: 12, color: c.onEvo),
                      Text(
                        l.legacy.explore_promoteToCurrent(line.current.number),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (g.childKeys.isEmpty)
            Text(
              l.legacy.explore_noChildren,
              style: UiText.sans(12, color: c.faint),
            )
          else
            _Kids(
              keys: g.childKeys,
              width: stacked ? width - 24 : _kidsWidth(width),
              selectable: !busy,
            ),
        ],
      ),
    );
    return _GenFrame(
      dim: !_open,
      children: [
        UiPressable(
          key: Key('explore-gen-${g.number}'),
          onTap: () => setState(() => _open = !_open),
          builder: (context, hover) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            color: hover ? c.hover.withValues(alpha: .5) : null,
            child: Row(
              spacing: 10,
              children: [
                ExploreGenTag(l.legacy.explore_gen(g.number), current: false),
                Expanded(
                  child: Row(
                    spacing: 10,
                    children: [
                      Flexible(
                        child: Text(
                          _summary(context, g),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(12, color: c.muted),
                        ),
                      ),
                      if (!_open)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 3,
                          children: [
                            for (final x in thumbs)
                              SizedBox(
                                width: 22,
                                height: 32,
                                child: ExploreImage(
                                  x.thumb ?? x.image,
                                  radius: 3,
                                  cacheWidth: 72,
                                  cacheHeight: 96,
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
                if (!_open && genPickedTotal > 0)
                  ExplorePill(
                    key: Key('explore-gen-${g.number}-picked'),
                    l.legacy.explore_pickedN(genPickedTotal),
                    tone: ExplorePillTone.evo,
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Text(
                      _open
                          ? l.legacy.explore_collapse
                          : l.legacy.explore_expand,
                      style: UiText.sans(
                        12.5,
                        weight: FontWeight.w500,
                        color: c.muted,
                      ),
                    ),
                    UiGlyph(
                      _open ? UiGlyphs.chevronUp : UiGlyphs.chevronDown,
                      size: 13,
                      color: c.muted,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_open)
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: c.line)),
                        ),
                        child: leftColumn,
                      ),
                      kidsBody,
                    ],
                  )
                : Stack(
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 270,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
                              child: leftColumn,
                            ),
                          ),
                          const SizedBox(width: 1),
                          Expanded(child: kidsBody),
                        ],
                      ),
                      Positioned(
                        left: 270,
                        top: 0,
                        bottom: 0,
                        width: 1,
                        child: ColoredBox(color: c.line),
                      ),
                    ],
                  ),
          ),
      ],
    );
  }
}
