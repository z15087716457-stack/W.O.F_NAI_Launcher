import 'package:nai_launcher/core/utils/primary_activator.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_icons.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_controls.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_glyph.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_lib_controls.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_menu.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_popover.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_text.dart';
import '../legacy_l10n.dart';
import 'explore_contract.dart';
import 'explore_format.dart';
import 'explore_page.dart';
import 'explore_parts.dart';

/// 卡片下方画师串的高度（2 行 11.5 / 1.45 + 上 6）。
const _captionHeight = 6.0 + 11.5 * 1.45 * 2 + 1;

/// 候选墙每行几张：大卡最窄 180、小卡最窄 120，列距 12。
int exploreColumns(double width, ExploreCardSize size) {
  final min = size == ExploreCardSize.large ? 180.0 : 120.0;
  return math.max(2, ((width + 12) / (min + 12)).floor());
}

/// 候选墙与键盘导航、大图浏览共用筛选后的顺序。
class ExploreWall extends StatefulWidget {
  const ExploreWall({super.key});

  @override
  State<ExploreWall> createState() => _ExploreWallState();
}

class _ExploreWallState extends State<ExploreWall> {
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
    final keys = ctrl.visibleKeys;

    if (keys.isEmpty) {
      return Center(
        key: const Key('explore-wall-empty'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            UiGlyph(UiGlyphs.inbox, size: 30, color: c.faint),
            Text(
              l.legacy.explore_filterEmpty,
              style: UiText.sans(13, color: c.muted),
            ),
            UiBtn(
              key: const Key('explore-filter-reset'),
              onTap: () => ctrl.setFilter(ExploreFilter.all),
              children: [Text(l.legacy.explore_showAll)],
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final inner = box.maxWidth - 28;
        final cols = exploreColumns(inner, scope.data.cardSize);
        ctrl.columns = cols;
        final w = (inner - 12 * (cols - 1)) / cols;
        final aspect = ctrl.candidateByKey(keys.first)!.aspect;
        return Scrollbar(
          key: const Key('explore-wall'),
          controller: _scroll,
          child: GridView.builder(
            key: PageStorageKey('explore-wall-${scope.data.run!.id}'),
            controller: _scroll,
            padding: EdgeInsets.fromLTRB(14, 14, 14, ctrl.selecting ? 84 : 18),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: 12,
              mainAxisSpacing: 14,
              mainAxisExtent: w / aspect + _captionHeight,
            ),
            itemCount: keys.length,
            itemBuilder: (context, i) => ExploreCard(
              key: ValueKey(keys[i]),
              candidate: ctrl.candidateByKey(keys[i])!,
            ),
          ),
        );
      },
    );
  }
}

/// 失败候选右键菜单：仅暴露重试与删除，避免无效的大图/套用/收藏项。
List<UiMenuItem> exploreFailedCandidateMenu(
  BuildContext context,
  ExploreCandidate x,
) {
  final l = context.l10n;
  final scope = ExploreScope.of(context);
  return [
    UiMenuItem(
      key: const Key('explore-menu-retry'),
      label: l.legacy.explore_retryFailed,
      glyph: UiGlyphs.retry,
      onTap: scope.actions.onRetryFailed,
    ),
    UiMenuItem(
      key: const Key('explore-menu-delete'),
      label: l.legacy.explore_delete,
      glyph: UiGlyphs.trash,
      danger: true,
      divider: true,
      onTap: () => scope.controller.delete([x.key]),
    ),
  ];
}

/// 候选右键 / “更多”菜单：大图 · 收藏 · 进化 · 存为块 · 套用 · 复制 │ 分组（勾选）· 新分组 · 移出 │ 删除。
List<UiMenuItem> exploreCandidateMenu(
  BuildContext context,
  ExploreCandidate x, {
  bool detail = true,
}) {
  final l = context.l10n;
  final scope = ExploreScope.of(context);
  final ctrl = scope.controller;
  final a = scope.actions;
  final run = scope.data.run!;
  final keys = ctrl.selecting && ctrl.selected.contains(x.key)
      ? [...ctrl.selected]
      : [x.key];
  final single = keys.length == 1;
  return [
    if (detail && single)
      UiMenuItem(
        label: l.legacy.explore_openLarge,
        glyph: UiGlyphs.expand,
        trailing: 'Enter',
        onTap: () => ctrl.openDetail(x.key),
      ),
    UiMenuItem(
      label: x.favorite
          ? l.legacy.explore_unfavorite
          : l.legacy.explore_favorite,
      glyph: UiGlyphs.heartLib,
      trailing: 'F',
      onTap: () => a.onSetFavorite(keys, !x.favorite),
    ),
    UiMenuItem(
      label: l.legacy.explore_addToEvolution,
      glyph: UiGlyphs.evo,
      trailing: 'E',
      onTap: () => ctrl.startEvolution(keys),
    ),
    UiMenuItem(
      label: l.legacy.explore_saveBlock,
      glyph: UiGlyphs.archive,
      onTap: () => ctrl.saveBlock(keys),
    ),
    if (single)
      UiMenuItem(
        label: l.legacy.explore_applyToEditor,
        glyph: UiGlyphs.enter,
        onTap: () => a.onApplyToEditor(x.key),
      ),
    UiMenuItem(
      label: l.legacy.explore_copyArtists,
      glyph: UiGlyphs.copy,
      trailing: 'Ctrl C',
      onTap: () => a.onCopyArtists(keys),
    ),
    for (final (i, g) in run.groups.indexed)
      UiMenuItem(
        key: Key('explore-menu-group-${g.id}'),
        label: g.name,
        glyph: UiGlyphs.folder,
        divider: i == 0,
        checked: x.groupId == g.id,
        trailing: i < 9 ? '${i + 1}' : null,
        onTap: () => a.onAssignGroup(keys, x.groupId == g.id ? null : g.id),
      ),
    UiMenuItem(
      key: const Key('explore-menu-new-group'),
      label: l.explore_newGroup,
      glyph: UiGlyphs.folderPlus,
      divider: run.groups.isEmpty,
      onTap: () => ctrl.beginAddGroup(keys),
    ),
    if (x.groupId != null)
      UiMenuItem(
        label: l.legacy.explore_ungroup,
        glyph: UiGlyphs.inbox,
        trailing: '0',
        onTap: () => a.onAssignGroup(keys, null),
      ),
    UiMenuItem(
      key: const Key('explore-menu-delete'),
      label: single
          ? l.legacy.explore_delete
          : l.legacy.explore_deleteN(keys.length),
      glyph: UiGlyphs.trash,
      danger: true,
      divider: true,
      trailing: 'Del',
      onTap: () => ctrl.delete(keys),
    ),
  ];
}

/// 候选卡：图（圆角 8、控件底）+ 2 行画师串。悬停出底部操作条和左上角勾选圈；
/// 单击看检查器，0.3 秒内再点一次开大图，Ctrl / Shift 单击多选，右键菜单。
class ExploreCard extends StatefulWidget {
  const ExploreCard({super.key, required this.candidate});
  final ExploreCandidate candidate;

  @override
  State<ExploreCard> createState() => _ExploreCardState();
}

class _ExploreCardState extends State<ExploreCard> with ExploreQuickOpen {
  var _hover = false;

  void _tap() {
    final scope = ExploreScope.of(context);
    final ctrl = scope.controller;
    final x = widget.candidate;
    final hw = HardwareKeyboard.instance;
    if (hw.isShiftPressed && x.done) return ctrl.selectRange(x.key);
    if ((hw.isPrimaryOrWindowsMetaPressed || ctrl.selecting) && x.done) {
      return ctrl.toggleSelect(x.key);
    }
    quickTap(ctrl, x.key);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final scope = ExploreScope.of(context);
    final ctrl = scope.controller;
    final x = widget.candidate;
    final focused = ctrl.focusKey == x.key && !ctrl.selecting;
    final selected = ctrl.selectedSet.contains(x.key);
    final group = x.groupId == null ? null : ctrl.groupsById[x.groupId!];
    final showHover = _hover && x.done;
    final showHoverBar = showHover && !ctrl.selecting;

    final Widget image = switch (x.state) {
      ExploreCandidateState.done => ExploreImage(
        x.thumb ?? x.image,
        fit: BoxFit.contain,
      ),
      ExploreCandidateState.pending => _StateFace(
        glyph: UiGlyphs.dice,
        color: c.faint,
        text: l.legacy.explore_queued(x.number),
      ),
      ExploreCandidateState.running => RepaintBoundary(
        child: _Running(number: x.number),
      ),
      ExploreCandidateState.failed => Tooltip(
        message: x.error ?? l.legacy.explore_failed,
        child: _StateFace(
          glyph: UiGlyphs.alert,
          color: c.error,
          text: l.legacy.explore_failed,
          sub: l.legacy.explore_failedHover,
          background: Color.alphaBlend(
            c.error.withValues(alpha: .08),
            c.control,
          ),
        ),
      ),
    };

    final card = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: ColoredBox(
                    color: c.control,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        image,
                        if (selected)
                          ColoredBox(color: c.accent.withValues(alpha: .14)),
                        if (x.done &&
                            !showHoverBar &&
                            (x.favorite || showHover))
                          Positioned(
                            top: 6,
                            right: 6,
                            child: _Heart(candidate: x),
                          ),
                        if (x.done && (ctrl.selecting || showHover || selected))
                          Positioned(
                            top: 6,
                            left: 6,
                            child: _Check(
                              key: Key('explore-check-${x.key}'),
                              on: selected,
                              onTap: () => ctrl.toggleSelect(x.key),
                            ),
                          ),
                        if (!showHoverBar && x.inEvolution)
                          Positioned(
                            left: 6,
                            bottom: 6,
                            child: Tooltip(
                              message: l.legacy.explore_parentTip,
                              child: Container(
                                width: 20,
                                height: 20,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: c.evo,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: UiGlyph(
                                  UiGlyphs.evo,
                                  size: 12,
                                  strokeWidth: 2.2,
                                  color: c.onEvo,
                                ),
                              ),
                            ),
                          ),
                        if (!showHoverBar && group != null)
                          Positioned(
                            right: 6,
                            bottom: 6,
                            child: _Badge(
                              glyph: UiGlyphs.folder,
                              text: group.name,
                              background: const Color(0xE0FFFFFF),
                              ink: const Color(0xFF222222),
                            ),
                          ),
                        if (showHoverBar)
                          Positioned(
                            left: 6,
                            right: 6,
                            bottom: 6,
                            child: _HoverBar(candidate: x),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (focused || selected)
                Positioned(
                  left: -4,
                  top: -4,
                  right: -4,
                  bottom: -4,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: c.accent, width: 2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: _captionHeight,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 6, 2, 0),
            child: x.done
                ? ExploreArtistsText(x.atoms, empty: l.legacy.explore_noArtists)
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );

    return RepaintBoundary(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          key: Key('explore-card-${x.key}'),
          behavior: HitTestBehavior.opaque,
          onTap: _tap,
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
          child: card,
        ),
      ),
    );
  }
}

/// 排队 / 失败的卡面：图标 22 + 一行字 12（+ 一行 11 弱色）。
class _StateFace extends StatelessWidget {
  const _StateFace({
    required this.glyph,
    required this.color,
    required this.text,
    this.sub,
    this.background,
  });
  final String glyph;
  final Color color;
  final String text;
  final String? sub;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return ColoredBox(
      color: background ?? c.control,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            UiGlyph(glyph, size: 22, color: color),
            Text(
              text,
              style: UiText.sans(12, weight: FontWeight.w500, color: color),
            ),
            if (sub != null) Text(sub!, style: UiText.sans(11, color: c.faint)),
          ],
        ),
      ),
    );
  }
}

/// 正在生成：控件底上一道斜向流光 + 转圈 + “生成中 #35”。
class _Running extends StatefulWidget {
  const _Running({required this.number});
  final int number;

  @override
  State<_Running> createState() => _RunningState();
}

class _RunningState extends State<_Running>
    with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _anim.stop();
    } else if (!_anim.isAnimating) {
      _anim.repeat();
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, child) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment(-1 + _anim.value * 4 - 1.5, -.6),
            end: Alignment(1 + _anim.value * 4 - 1.5, .6),
            colors: [c.control, c.hover, c.control],
          ),
        ),
        child: child,
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            const UiSpinner(size: 22),
            Text(
              l.legacy.explore_generatingN(widget.number),
              style: UiText.sans(12, weight: FontWeight.w500, color: c.accent),
            ),
          ],
        ),
      ),
    );
  }
}

/// 右上角收藏（原型 `.heart`）：26 圆、黑 42% 底白心；已收藏白底红心。
class _Heart extends StatelessWidget {
  const _Heart({required this.candidate});
  final ExploreCandidate candidate;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final scope = ExploreScope.of(context);
    final on = candidate.favorite;
    return Tooltip(
      message: on
          ? context.l10n.legacy.explore_unfavorite
          : context.l10n.legacy.explore_favorite,
      child: UiPressable(
        key: Key('explore-heart-${candidate.key}'),
        onTap: () => scope.actions.onSetFavorite([candidate.key], !on),
        builder: (context, hover) => Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on
                ? Colors.white
                : Colors.black.withValues(alpha: hover ? .6 : .42),
            shape: BoxShape.circle,
          ),
          child: Icon(
            on ? StudioIcons.galleryHeartFilled : StudioIcons.galleryHeart,
            size: 14,
            color: on ? c.fav : Colors.white,
          ),
        ),
      ),
    );
  }
}

/// 左上角勾选（原型 `.chk`）：22 圆、2px 白边、黑 25% 底；勾上强调色实心 + 白勾。
class _Check extends StatelessWidget {
  const _Check({super.key, required this.on, required this.onTap});
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return UiPressable(
      onTap: onTap,
      builder: (context, hover) => Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on
              ? c.accent
              : Colors.black.withValues(alpha: hover ? .4 : .25),
          shape: BoxShape.circle,
          border: Border.all(color: on ? c.accent : Colors.white, width: 2),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 3,
              offset: Offset(0, 1),
            ),
          ],
        ),
        child: on
            ? const UiGlyph(
                UiGlyphs.check,
                size: 12,
                strokeWidth: 3,
                color: Colors.white,
              )
            : null,
      ),
    );
  }
}

/// 卡片角标（原型 `.bdg`）：20 高、圆角 6、11 / w600，图标 11。
class _Badge extends StatelessWidget {
  const _Badge({
    required this.glyph,
    required this.text,
    required this.background,
    required this.ink,
  });
  final String glyph;
  final String text;
  final Color background;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    height: 20,
    constraints: const BoxConstraints(maxWidth: 110),
    padding: const EdgeInsets.symmetric(horizontal: 6),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        UiGlyph(glyph, size: 11, color: ink),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiText.sans(
              11,
              weight: FontWeight.w600,
              color: ink,
              height: 1,
            ),
          ),
        ),
      ],
    ),
  );
}

/// 悬停操作条（原型 `.hov`）：34 高、圆角 8、深色 72% 底；收藏 · 加入进化 · 存为块 · 看大图 · 更多。
class _HoverBar extends StatelessWidget {
  const _HoverBar({required this.candidate});
  final ExploreCandidate candidate;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scope = ExploreScope.of(context);
    final ctrl = scope.controller;
    final x = candidate;
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 156;
        final iconSize = compact ? 13.5 : 15.0;
        Widget b(String tip, Widget icon, VoidCallback onTap, String key) {
          final button = Tooltip(
            message: tip,
            child: UiPressable(
              key: Key('explore-hover-$key-${x.key}'),
              onTap: onTap,
              builder: (context, hover) => Container(
                width: compact ? null : 30,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: hover ? const Color(0x2EFFFFFF) : null,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: icon,
              ),
            ),
          );
          return compact ? Expanded(child: button) : button;
        }

        return Container(
          height: compact ? 30 : 34,
          padding: compact ? const EdgeInsets.symmetric(horizontal: 2) : null,
          decoration: BoxDecoration(
            color: const Color(0xB8141414),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              b(
                x.favorite
                    ? l.legacy.explore_unfavorite
                    : l.legacy.explore_favorite,
                Icon(
                  x.favorite
                      ? StudioIcons.galleryHeartFilled
                      : StudioIcons.galleryHeart,
                  size: iconSize,
                  color: x.favorite ? context.ui.fav : Colors.white,
                ),
                () => scope.actions.onSetFavorite([x.key], !x.favorite),
                'fav',
              ),
              b(
                l.legacy.explore_addToEvolution,
                UiGlyph(UiGlyphs.evo, size: iconSize, color: Colors.white),
                () => ctrl.startEvolution([x.key]),
                'evo',
              ),
              b(
                l.legacy.explore_saveBlock,
                UiGlyph(UiGlyphs.archive, size: iconSize, color: Colors.white),
                () => ctrl.saveBlock([x.key]),
                'block',
              ),
              b(
                l.legacy.explore_openLarge,
                UiGlyph(UiGlyphs.expand, size: iconSize, color: Colors.white),
                () => ctrl.openDetail(x.key),
                'open',
              ),
              Builder(
                builder: (bctx) => b(
                  l.legacy.explore_more,
                  UiGlyph(UiGlyphs.more, size: iconSize, color: Colors.white),
                  () {
                    final box = bctx.findRenderObject()! as RenderBox;
                    ctrl.openMenu(
                      UiPopoverAnchor(
                        box.localToGlobal(Offset(0, box.size.height + 4)),
                      ),
                      exploreCandidateMenu(context, x),
                    );
                  },
                  'more',
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 多选浮条（原型 `.selbar`）：圆角 12、正文色底、窗口底色字；已选 N 张 │ 收藏 · 分组 ▾ · 存为块 · 开始进化 │ 删除 · 关闭。
class ExploreSelectionBar extends StatelessWidget {
  const ExploreSelectionBar({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final scope = ExploreScope.of(context);
    final ctrl = scope.controller;
    final run = scope.data.run!;
    final keys = [...ctrl.selected];
    final any = keys.isNotEmpty;
    final allFav =
        any && keys.every((k) => ctrl.candidateByKey(k)?.favorite ?? false);
    final fg = c.bg;

    Widget sep() => Container(
      width: 1,
      height: 20,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: fg.withValues(alpha: .25),
    );

    Widget b(
      String key,
      List<Widget> children,
      VoidCallback? onTap, {
      Color? bg,
      Color? ink,
      String? tip,
    }) {
      final baseInk = ink ?? fg;
      final resolvedInk = any ? baseInk : baseInk.withValues(alpha: .45);
      final resolvedBg = bg == null
          ? null
          : (any ? bg : bg.withValues(alpha: .45));
      final w = UiPressable(
        key: Key('explore-sel-$key'),
        onTap: any ? onTap : null,
        builder: (context, hover) => Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 11),
          decoration: BoxDecoration(
            color: resolvedBg != null
                ? (hover && any
                      ? Color.lerp(resolvedBg, Colors.black, .08)
                      : resolvedBg)
                : (hover && any ? fg.withValues(alpha: .14) : null),
            borderRadius: BorderRadius.circular(7),
          ),
          child: IconTheme.merge(
            data: IconThemeData(color: resolvedInk),
            child: DefaultTextStyle.merge(
              style: UiText.sans(
                12.5,
                weight: FontWeight.w500,
                color: resolvedInk,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: children,
              ),
            ),
          ),
        ),
      );
      return tip == null ? w : Tooltip(message: tip, child: w);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Container(
        key: const Key('explore-selection-bar'),
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        decoration: BoxDecoration(
          color: c.ink,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: ExploreFormat.shadow(c),
              blurRadius: 30,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Text(
                any
                    ? l.legacy.explore_selectedN(keys.length)
                    : l.legacy.explore_selectHint,
                style: UiText.sans(12.5, weight: FontWeight.w600, color: fg),
              ),
              const SizedBox(width: 4),
              sep(),
              b('fav', [
                Icon(
                  allFav
                      ? StudioIcons.galleryHeartFilled
                      : StudioIcons.galleryHeart,
                  size: 15,
                  color: any ? fg : fg.withValues(alpha: .45),
                ),
                Text(
                  allFav
                      ? l.legacy.explore_unfavorite
                      : l.legacy.explore_favorite,
                ),
              ], () => scope.actions.onSetFavorite(keys, !allFav)),
              Builder(
                builder: (bctx) => b(
                  'group',
                  [
                    UiGlyph(
                      UiGlyphs.folder,
                      size: 15,
                      color: any ? fg : fg.withValues(alpha: .45),
                    ),
                    Text(l.legacy.explore_group),
                    UiGlyph(
                      UiGlyphs.chevronDown,
                      size: 12,
                      color: any ? fg : fg.withValues(alpha: .45),
                    ),
                  ],
                  () {
                    final box = bctx.findRenderObject()! as RenderBox;
                    ctrl.openMenu(
                      UiPopoverAnchor(
                        box.localToGlobal(Offset.zero) - const Offset(0, 6),
                        alignBottom: true,
                      ),
                      [
                        for (final (i, g) in run.groups.indexed)
                          UiMenuItem(
                            key: Key('explore-sel-group-${g.id}'),
                            label: g.name,
                            glyph: UiGlyphs.folder,
                            trailing: i < 9 ? '${i + 1}' : null,
                            onTap: () =>
                                scope.actions.onAssignGroup(keys, g.id),
                          ),
                        UiMenuItem(
                          label: l.explore_newGroup,
                          glyph: UiGlyphs.folderPlus,
                          divider: run.groups.isNotEmpty,
                          onTap: () => ctrl.beginAddGroup(keys),
                        ),
                        UiMenuItem(
                          label: l.legacy.explore_ungroup,
                          glyph: UiGlyphs.inbox,
                          trailing: '0',
                          onTap: () => scope.actions.onAssignGroup(keys, null),
                        ),
                      ],
                    );
                  },
                ),
              ),
              b('block', [
                UiGlyph(
                  UiGlyphs.archive,
                  size: 15,
                  color: any ? fg : fg.withValues(alpha: .45),
                ),
                Text(l.legacy.explore_saveBlock),
              ], () => ctrl.saveBlock(keys)),
              b(
                'evo',
                [
                  UiGlyph(
                    UiGlyphs.evo,
                    size: 15,
                    color: any ? c.onEvo : c.onEvo.withValues(alpha: .45),
                  ),
                  Text(l.legacy.explore_startEvolution),
                ],
                () => ctrl.startEvolution(keys),
                bg: c.evo,
                ink: c.onEvo,
              ),
              sep(),
              b(
                'delete',
                [
                  UiGlyph(
                    UiGlyphs.trash,
                    size: 15,
                    color: any ? c.fav : c.fav.withValues(alpha: .45),
                  ),
                ],
                () => ctrl.delete(keys),
                tip: l.legacy.explore_deleteN(keys.length),
              ),
              UiPressable(
                key: const Key('explore-sel-close'),
                onTap: () => ctrl.setSelecting(false),
                builder: (context, hover) => Tooltip(
                  message: l.legacy.explore_selectExit,
                  child: Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: hover ? fg.withValues(alpha: .14) : null,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: UiGlyph(UiGlyphs.close, size: 14, color: fg),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 子代 / 小图卡：给进化页签复用的点击逻辑（单击看检查器，0.3 秒内再点开大图）。
mixin ExploreQuickOpen<T extends StatefulWidget> on State<T> {
  DateTime? _quickTap;

  void quickTap(ExploreController ctrl, String key) {
    final now = DateTime.now();
    final again =
        _quickTap != null &&
        now.difference(_quickTap!) < const Duration(milliseconds: 300);
    _quickTap = now;
    if (again && ctrl.focusKey == key) {
      _quickTap = null;
      ctrl.openDetail(key);
    } else {
      ctrl.focus(key);
    }
  }
}
