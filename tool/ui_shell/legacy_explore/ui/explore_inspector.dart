import 'package:flutter/material.dart';

import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_icons.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_controls.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_glyph.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_lib_controls.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_text.dart';
import '../legacy_l10n.dart';
import 'explore_contract.dart';
import 'explore_format.dart';
import 'explore_page.dart';
import 'explore_parts.dart';

/// 检查器 340：头部 61（#27 · 今天 18:54）+ 可滚动内容 + 底部（完整提示词 · 删除）。
/// 内容按当前对象切换：单张 / 子代 / 多选 / 排队失败 / 空。
/// [drawer] 时是窄窗口里盖在舞台上的抽屉（带关闭）。
class ExploreInspector extends StatelessWidget {
  const ExploreInspector({super.key, this.drawer = false});
  final bool drawer;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final scope = ExploreScope.of(context);
    final ctrl = scope.controller;
    final multi = ctrl.selecting && ctrl.selected.length > 1;
    final x = multi
        ? null
        : ctrl.candidateByKey(
            ctrl.selecting && ctrl.selected.length == 1
                ? ctrl.selected.first
                : ctrl.focusKey ?? '',
          );

    final Widget title;
    final Widget body;
    if (multi) {
      title = Text(l.legacy.explore_selectedN(ctrl.selected.length));
      body = _Multi(keys: [...ctrl.selected]);
    } else if (x == null) {
      title = Text(l.legacy.explore_inspector);
      body = const _Empty();
    } else {
      title = Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Text(
            x.op != null ? l.legacy.explore_childN(x.number) : '#${x.number}',
          ),
          if (x.op != null)
            ExplorePill(
              l.legacy.explore_genOp(
                x.generation ?? 1,
                ExploreFormat.opLabel(l, x.op!),
              ),
              tone: ExplorePillTone.evo,
            )
          else if (x.createdAt case final time?)
            Text(
              ExploreFormat.when(context, time, scope.data.now),
              style: UiText.sans(12, color: c.muted),
            ),
        ],
      );
      body = x.done
          ? _Single(key: ValueKey('insp-${x.key}'), candidate: x)
          : _State(candidate: x);
    }

    return Container(
      key: const Key('explore-inspector'),
      width: StyleExplorePage.inspectorWidth,
      decoration: BoxDecoration(
        color: c.panel,
        border: drawer ? null : Border(left: BorderSide(color: c.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WindowHeader(
            enabled: !drawer,
            minimumInlineWidth: 0,
            inlineDragWidth: 8,
            dragBackground: !drawer,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.line)),
            ),
            child: SizedBox(
              height: 60,
              child: Padding(
                padding: EdgeInsets.only(
                  left: 14,
                  right: !drawer && WindowChromeScope.activeOf(context)
                      ? 0
                      : 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: DefaultTextStyle.merge(
                        style: UiText.sans(
                          14,
                          weight: FontWeight.w700,
                          color: c.ink,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: title,
                        ),
                      ),
                    ),
                    if (drawer)
                      UiIconBox(
                        key: const Key('explore-drawer-close'),
                        glyph: UiGlyphs.close,
                        size: 28,
                        tooltip: l.legacy.explore_hideInspector,
                        onTap: ctrl.closeDrawer,
                      ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            Icon(StudioIcons.galleryImage, size: 30, color: c.faint),
            Text(
              context.l10n.legacy.explore_inspectorEmpty,
              textAlign: TextAlign.center,
              style: UiText.sans(12.5, color: c.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// 检查器大图（原型 `.iim`）：圆角 8、控件底，图完整显示；右上角放大、底部左右切换。
class _Image extends StatelessWidget {
  const _Image({required this.candidate, required this.height});
  final ExploreCandidate candidate;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final scope = ExploreScope.of(context);
    final ctrl = scope.controller;
    final x = candidate;
    final List<String> list;
    if (ctrl.tab == ExploreTab.candidates) {
      list = ctrl.visibleKeys;
    } else {
      final line = scope.data.run!.lines
          .where((e) => e.id == ctrl.lineId)
          .firstOrNull;
      final owningGen = line?.generations
          .where((g) => g.childKeys.contains(x.key))
          .firstOrNull;
      list = owningGen?.childKeys ?? line?.current.childKeys ?? const <String>[];
    }
    final i = list.indexOf(x.key);
    Widget btn(String glyph, String tip, VoidCallback? onTap, String key) =>
        Tooltip(
          message: tip,
          child: UiPressable(
            key: Key(key),
            onTap: onTap,
            builder: (context, hover) => Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: hover ? .62 : .45),
                borderRadius: BorderRadius.circular(7),
              ),
              child: UiGlyph(
                glyph,
                size: 15,
                color: onTap == null ? Colors.white38 : Colors.white,
              ),
            ),
          ),
        );
    final resolvedHeight = (312 / x.aspect).clamp(180.0, height);
    return GestureDetector(
      onTap: () => ctrl.openDetail(x.key),
      child: Container(
        key: const Key('explore-inspector-image'),
        height: resolvedHeight,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: c.control,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExploreImage(
              x.image ?? x.thumb,
              fit: BoxFit.contain,
              cacheWidth: 640,
              cacheHeight: 768,
            ),
            Positioned(
              top: 8,
              right: 8,
              child: btn(
                UiGlyphs.expand,
                l.legacy.explore_openLarge,
                () => ctrl.openDetail(x.key),
                'explore-inspector-open',
              ),
            ),
            if (list.length > 1)
              Positioned(
                left: 8,
                right: 8,
                bottom: 8,
                child: Row(
                  children: [
                    btn(
                      UiGlyphs.chevronLeft,
                      l.legacy.explore_previous,
                      i > 0 ? () => ctrl.focus(list[i - 1]) : null,
                      'explore-inspector-prev',
                    ),
                    const Spacer(),
                    btn(
                      UiGlyphs.chevronRight,
                      l.legacy.explore_next,
                      i >= 0 && i < list.length - 1
                          ? () => ctrl.focus(list[i + 1])
                          : null,
                      'explore-inspector-next',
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

/// 单张 / 子代：图 · 本张抽到（子代：怎么来的）· 2 × 2 操作 · 分组 · 参数 —— 底部 完整提示词 / 删除。
class _Single extends StatefulWidget {
  const _Single({super.key, required this.candidate});
  final ExploreCandidate candidate;

  @override
  State<_Single> createState() => _SingleState();
}

class _SingleState extends State<_Single> {
  var _prompt = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final scope = ExploreScope.of(context);
    final ctrl = scope.controller;
    final a = scope.actions;
    final x = widget.candidate;
    final child = x.op != null;

    final List<Widget> origin;
    if (child) {
      final parents = [
        for (final k in x.parentKeys)
          if (ctrl.candidateByKey(k) case final p?) p,
      ];
      final color = ExploreFormat.opColor(x.op!);
      origin = [
        ExploreSect(l.legacy.explore_origin),
        ExploreBox(
          gap: 8,
          children: [
            for (final p in parents)
              UiPressable(
                onTap: () => ctrl.focus(p.key),
                builder: (context, hover) => Row(
                  spacing: 8,
                  children: [
                    Container(
                      width: 26,
                      height: 38,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: ExploreImage(
                        p.thumb ?? p.image,
                        cacheWidth: 96,
                        cacheHeight: 128,
                      ),
                    ),
                    Expanded(
                      child: ExploreArtistsText(
                        p.atoms,
                        maxLines: 2,
                        size: 12,
                        color: hover ? c.accent : null,
                      ),
                    ),
                  ],
                ),
              ),
            Row(
              spacing: 6,
              children: [
                UiGlyph(UiGlyphs.arrowDown, size: 13, color: color),
                Expanded(
                  child: Text(
                    [ExploreFormat.opLabel(l, x.op!), ?x.opNote].join('：'),
                    style: UiText.sans(12, color: c.muted),
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final atom in x.atoms)
                  ExploreAtomChip(
                    atom,
                    highlight: x.changedAtoms.contains(atom) ? color : null,
                  ),
              ],
            ),
            if (x.removedAtoms.isNotEmpty) ...[
              Row(
                spacing: 5,
                children: [
                  Text(
                    l.legacy.explore_removedAtoms,
                    style: UiText.sans(11, color: c.faint),
                  ),
                ],
              ),
              Wrap(
                key: const Key('explore-inspector-removed'),
                spacing: 5,
                runSpacing: 5,
                children: [
                  for (final atom in x.removedAtoms)
                    ExploreAtomChip(atom, struck: true),
                ],
              ),
            ],
          ],
        ),
      ];
    } else {
      origin = [
        ExploreSect(
          l.legacy.explore_drawn,
          trailing: ExploreLink(
            key: const Key('explore-copy-artists'),
            label: l.legacy.explore_copyArtists,
            glyph: UiGlyphs.copy,
            onTap: () => a.onCopyArtists([x.key]),
          ),
        ),
        for (final d in x.draws) ExploreDrawBox(d),
      ];
    }

    final currentLine = scope.data.run?.lines
        .where((e) => e.id == ctrl.lineId)
        .firstOrNull;
    final isLineChild =
        ctrl.tab == ExploreTab.evolution &&
        (currentLine?.generations.any((g) => g.childKeys.contains(x.key)) ??
            false);
    final pickedNext = ctrl.selectedSet.contains(x.key);

    final acts = [
      ExploreActTile(
        key: const Key('explore-act-favorite'),
        glyph: UiGlyphs.heartLib,
        filled: x.favorite,
        on: x.favorite,
        label: x.favorite
            ? l.legacy.explore_favorited
            : l.legacy.explore_favorite,
        keyLabel: 'F',
        onTap: () => a.onSetFavorite([x.key], !x.favorite),
      ),
      if (isLineChild)
        ExploreActTile(
          key: const Key('explore-act-pick-next'),
          glyph: UiGlyphs.check,
          color: c.evo,
          on: pickedNext,
          label: pickedNext
              ? l.legacy.explore_pickedNextGen
              : l.legacy.explore_pickNextGen,
          keyLabel: l.legacy.explore_keySpace,
          onTap: () => ctrl.toggleSelect(x.key),
        ),
      ExploreActTile(
        key: const Key('explore-act-evolution'),
        glyph: UiGlyphs.evo,
        color: c.evo,
        label: l.legacy.explore_addToEvolution,
        keyLabel: 'E',
        onTap: () => ctrl.startEvolution([x.key]),
      ),
      ExploreActTile(
        key: const Key('explore-act-block'),
        glyph: UiGlyphs.archive,
        label: l.legacy.explore_saveBlock,
        onTap: () => ctrl.saveBlock([x.key]),
      ),
      ExploreActTile(
        key: const Key('explore-act-apply'),
        glyph: UiGlyphs.enter,
        label: l.legacy.explore_applyToEditor,
        onTap: () => a.onApplyToEditor(x.key),
      ),
      if (child)
        ExploreActTile(
          key: const Key('explore-act-open'),
          glyph: UiGlyphs.expand,
          label: l.legacy.explore_openLarge,
          onTap: () => ctrl.openDetail(x.key),
        ),
    ];

    final kv = <(String, String)>[
      if (x.model != null) (l.legacy.explore_model, x.model!),
      if (x.seed != null) (l.legacy.explore_seed, '${x.seed}'),
      if (x.elapsed != null)
        (l.legacy.explore_elapsed, ExploreFormat.seconds(x.elapsed!)),
      (
        l.legacy.explore_params,
        [
          '${x.width}×${x.height}',
          if (x.steps != null) l.legacy.explore_steps(x.steps!),
          if (x.scale != null) 'CFG ${ExploreFormat.scale(x.scale!)}',
        ].join(' · '),
      ),
      if (x.sampler != null) (l.legacy.explore_sampler, x.sampler!),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            key: const Key('explore-inspector-scroll'),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Image(candidate: x, height: child ? 340 : 372),
                const SizedBox(height: 14),
                ...origin.expand((w) => [w, const SizedBox(height: 6)]),
                const SizedBox(height: 8),
                ExploreActGrid(children: acts),
                const SizedBox(height: 14),
                UiDisclosure(
                  key: const Key('explore-inspector-details'),
                  label:
                      '${l.legacy.explore_groups} · ${l.legacy.explore_params}',
                  summary: l.legacy.explore_groupsHint,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _GroupChips(keys: [x.key], current: x.groupId),
                      const SizedBox(height: 14),
                      for (final (k, v) in kv) ExploreKVRow(label: k, value: v),
                    ],
                  ),
                ),
                if (_prompt) ...[
                  const SizedBox(height: 14),
                  ExploreSect(
                    l.legacy.explore_fullPrompt,
                    trailing: ExploreCopyLink(
                      label: l.legacy.explore_copy,
                      text: x.prompt,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    key: const Key('explore-inspector-prompt'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: c.raised,
                      border: Border.all(color: c.line),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: ExplorePromptText(text: x.prompt, hits: x.hits),
                  ),
                  if (x.negative.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    ExploreSect(l.legacy.explore_negative),
                    const SizedBox(height: 6),
                    Text(
                      x.negative,
                      style: UiText.sans(12, color: c.muted, height: 1.6),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          child: Row(
            children: [
              UiBtn(
                key: const Key('explore-inspector-prompt-toggle'),
                tone: UiBtnTone.ghost,
                onTap: () => setState(() => _prompt = !_prompt),
                children: [
                  Text(l.legacy.explore_fullPrompt),
                  UiGlyph(
                    _prompt ? UiGlyphs.chevronUp : UiGlyphs.chevronDown,
                    size: 13,
                  ),
                ],
              ),
              const Spacer(),
              UiBtn(
                key: const Key('explore-inspector-delete'),
                tone: UiBtnTone.ghost,
                color: c.error,
                onTap: () => ctrl.delete([x.key]),
                children: [
                  UiGlyph(UiGlyphs.trash, size: 14, color: c.error),
                  Text(l.legacy.explore_delete),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 分组胶囊（原型 `.fc`）：26 高、圆角 13、描边 + 抬起底、12 次要色；当前组强调色描边 + 7% 底 + 勾。
/// 行尾 “+ 新分组” 原地输入。
class _GroupChips extends StatefulWidget {
  const _GroupChips({required this.keys, required this.current});
  final List<String> keys;
  final String? current;

  @override
  State<_GroupChips> createState() => _GroupChipsState();
}

class _GroupChipsState extends State<_GroupChips> {
  var _adding = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final scope = ExploreScope.of(context);
    final run = scope.data.run!;
    Widget chip(
      String label,
      bool on,
      VoidCallback onTap, {
      Key? key,
      String? glyph,
    }) => UiPressable(
      key: key,
      onTap: onTap,
      builder: (context, hover) => Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: on
              ? Color.alphaBlend(c.accent.withValues(alpha: .07), c.raised)
              : (hover ? c.hover : c.raised),
          border: Border.all(color: on ? c.accent : c.line),
          borderRadius: BorderRadius.circular(13),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            if (on)
              UiGlyph(
                UiGlyphs.check,
                size: 12,
                strokeWidth: 2.4,
                color: c.accent,
              )
            else if (glyph != null)
              UiGlyph(glyph, size: 12, color: c.faint),
            Text(
              label,
              style: UiText.sans(
                12,
                weight: on ? FontWeight.w600 : FontWeight.w400,
                color: on ? c.accent : c.muted,
              ),
            ),
          ],
        ),
      ),
    );
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final g in run.groups)
          chip(
            g.name,
            widget.current == g.id,
            () => scope.actions.onAssignGroup(
              widget.keys,
              widget.current == g.id ? null : g.id,
            ),
            key: Key('explore-insp-group-${g.id}'),
          ),
        if (_adding)
          ExploreInlineInput(
            key: const Key('explore-insp-group-input'),
            hint: l.explore_groupName,
            height: 26,
            radius: 13,
            style: UiText.sans(12, color: c.ink),
            onSubmit: (v) {
              setState(() => _adding = false);
              scope.actions.onCreateGroup(v, widget.keys);
            },
            onCancel: () => setState(() => _adding = false),
          )
        else
          chip(
            l.explore_newGroup,
            false,
            () => setState(() => _adding = true),
            key: const Key('explore-insp-new-group'),
            glyph: UiGlyphs.plus,
          ),
      ],
    );
  }
}

/// 排队 / 生成中 / 失败：占位图 + 状态说明（失败时原因和重试）。
class _State extends StatelessWidget {
  const _State({required this.candidate});
  final ExploreCandidate candidate;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final x = candidate;
    final failed = x.state == ExploreCandidateState.failed;
    final (glyph, color, text) = switch (x.state) {
      ExploreCandidateState.failed => (
        UiGlyphs.alert,
        c.error,
        l.legacy.explore_failed,
      ),
      ExploreCandidateState.running => (
        UiGlyphs.dice,
        c.accent,
        l.legacy.explore_generatingN(x.number),
      ),
      _ => (UiGlyphs.dice, c.faint, l.legacy.explore_queued(x.number)),
    };
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Container(
            height: 372,
            decoration: BoxDecoration(
              color: failed
                  ? Color.alphaBlend(c.error.withValues(alpha: .08), c.control)
                  : c.control,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  if (x.state == ExploreCandidateState.running)
                    const UiSpinner(size: 22)
                  else
                    UiGlyph(glyph, size: 24, color: color),
                  Text(
                    text,
                    style: UiText.sans(
                      13,
                      weight: FontWeight.w500,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (failed) ...[
            ExploreBox(
              children: [
                ExploreSect(l.legacy.explore_failReason, color: c.error),
                Text(
                  x.error ?? l.legacy.explore_failed,
                  style: UiText.sans(12.5, color: c.ink),
                ),
              ],
            ),
            UiBtn(
              key: const Key('explore-inspector-retry'),
              expand: true,
              onTap: ExploreScope.of(context).actions.onRetryFailed,
              children: [
                const UiGlyph(UiGlyphs.retry, size: 14),
                Text(l.legacy.explore_retryFailed),
              ],
            ),
            UiBtn(
              key: const Key('explore-inspector-delete'),
              expand: true,
              tone: UiBtnTone.ghost,
              color: c.error,
              onTap: () => ExploreScope.of(context).controller.delete([x.key]),
              children: [
                UiGlyph(UiGlyphs.trash, size: 14, color: c.error),
                Text(l.legacy.explore_delete),
              ],
            ),
          ] else
            Text(
              l.legacy.explore_waitHint,
              textAlign: TextAlign.center,
              style: UiText.sans(12, color: c.muted),
            ),
        ],
      ),
    );
  }
}

/// 多选：缩略图（2 列，最多 6 张，多了最后一张写 +N）· 合在一起的画师（去重）· 说明。
class _Multi extends StatelessWidget {
  const _Multi({required this.keys});
  final List<String> keys;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final scope = ExploreScope.of(context);
    final ctrl = scope.controller;
    final cands = [
      for (final k in keys)
        if (ctrl.candidateByKey(k) case final x?) x,
    ];
    if (cands.isEmpty) return const _Empty();
    final shown = cands.take(cands.length > 6 ? 5 : 6).toList();
    final more = cands.length - shown.length;
    final atoms = {for (final x in cands) ...x.atoms}.toList();
    final cells = <Widget>[
      for (final x in shown)
        AspectRatio(
          aspectRatio: x.aspect,
          child: ExploreImage(
            x.thumb ?? x.image,
            radius: 8,
            cacheWidth: 280,
            cacheHeight: 360,
          ),
        ),
      if (more > 0)
        AspectRatio(
          aspectRatio: shown.first.aspect,
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.control,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '+$more',
              style: UiText.mono(16, weight: FontWeight.w600, color: c.muted),
            ),
          ),
        ),
    ];
    return SingleChildScrollView(
      key: const Key('explore-inspector-multi'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          ExploreActGrid(children: cells),
          ExploreSect(
            l.legacy.explore_mergedArtists(atoms.length),
            trailing: ExploreLink(
              label: l.legacy.explore_copyArtists,
              glyph: UiGlyphs.copy,
              onTap: () => scope.actions.onCopyArtists(keys),
            ),
          ),
          ExploreBox(
            children: [
              Wrap(
                spacing: 5,
                runSpacing: 5,
                children: [for (final a in atoms) ExploreAtomChip(a)],
              ),
            ],
          ),
          Text(
            l.legacy.explore_multiHint,
            style: UiText.sans(11, color: c.faint),
          ),
          const SizedBox(height: 4),
          ExploreSect(l.legacy.explore_groups),
          _GroupChips(
            keys: keys,
            current: cands.every((x) => x.groupId == cands.first.groupId)
                ? cands.first.groupId
                : null,
          ),
        ],
      ),
    );
  }
}
