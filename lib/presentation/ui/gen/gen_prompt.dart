import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_new_badge.dart';
import '../../widgets/common/studio_icons.dart';
import '../../widgets/common/translation_icon.dart';
import '../../widgets/bridge/bridge_link_icon.dart';
import '../agent/agent_glyphs.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_keycap.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_resource_kind.dart';
import '../kit/ui_text.dart';
import 'gen_contract.dart';
import 'gen_format.dart';
import 'gen_page.dart';
import 'gen_parts.dart';
import 'gen_resource_window.dart';

/// 基础提示词卡（原型 `.card`）：页签 + 桥接 + 工具按钮 │ 编辑器 │ 透明背景 · 预设 │ token 条。
class GenPromptModule extends StatelessWidget {
  const GenPromptModule({super.key});

  @override
  Widget build(BuildContext context) {
    return const GenModule(
      key: Key('gen-prompt'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(8, 8, 8, 2),
            child: _PromptHead(),
          ),
          _BaseEditorArea(),
          _PromptFoot(),
          _PromptTokenBar(),
        ],
      ),
    );
  }
}

class _BaseEditorArea extends StatelessWidget {
  const _BaseEditorArea();

  @override
  Widget build(BuildContext context) {
    final negative = GenScope.of(
      context,
      GenAspect.promptEditor,
    ).data.prompt.negative;
    return GenEditorArea(target: GenEditorTarget.base(negative: negative));
  }
}

class _PromptTokenBar extends StatelessWidget {
  const _PromptTokenBar();

  @override
  Widget build(BuildContext context) {
    final tokens = GenScope.of(
      context,
      GenAspect.promptTokens,
    ).data.prompt.tokens;
    return GenTokenBar(tokens: tokens);
  }
}

/// 编辑器槽位（原型 `.ptext`）。清空入口只保留在全屏编辑顶栏；
/// 内联 × 已按 10-25 反馈移除，误清可用 Ctrl+Z 撤销。
class GenEditorArea extends StatelessWidget {
  const GenEditorArea({
    super.key,
    required this.target,
    this.padding = const EdgeInsets.fromLTRB(12, 6, 12, 4),
  });
  final GenEditorTarget target;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final scope = GenScope.of(context, GenAspect.promptEditor);
    return Padding(
      key: Key('gen-editor-$target'),
      padding: padding,
      child: scope.slots.editor(context, target),
    );
  }
}

class _PromptHead extends StatelessWidget {
  const _PromptHead();

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final scope = GenScope.of(context, GenAspect.promptHead);
    final data = scope.data;
    final p = data.prompt;
    final l = context.l10n;
    final tools = p.tools;
    final buttons = <Widget>[
      if (tools.palettePinned)
        Builder(
          builder: (context) => GenIb(
            key: const Key('gen-tool-palette'),
            animatedIcon: StudioIcons.promptBlockPalette,
            glyphSize: 15,
            tooltip: l.gen_toolPalette,
            onTap: () => scope.actions.onOpenPalette(genRectOf(context)),
          ),
        ),
      if (tools.dockPinned)
        GenIb(
          key: const Key('gen-tool-dock'),
          animatedIcon: StudioIcons.promptBlocks,
          glyphSize: 16,
          active: data.layout.dockOpen,
          tooltip: l.gen_toolDock,
          onTap: () => scope.actions.onLayoutChanged(
            data.layout.copyWith(dockOpen: !data.layout.dockOpen),
          ),
        ),
      if (tools.translatePinned) const _Translate(),
      if ((tools.resourceWindowsPinned ||
              tools.resourceWindowVisibility !=
                  ResourceWindowVisibility.closed) &&
          scope.actions.onToggleResourceWindow != null)
        const GenResourceWindowToggle(key: Key('gen-tool-resources')),
      if (tools.agentPinned && scope.slots.agentToggle != null)
        scope.slots.agentToggle!,
    ];
    final menu = Builder(
      builder: (context) => GenIb(
        key: const Key('gen-tool-menu'),
        animateOnTap: true,
        icon: GenNaiIcon(
          'prompt-chunk',
          size: 16,
          color: scope.controller.popoverTag == #tools ? c.ink : c.muted,
        ),
        active: scope.controller.popoverTag == #tools,
        tooltip: l.gen_toolsMenu,
        onTap: () => scope.controller.openPopover(
          genBelow(context, dy: 4, right: true),
          (_) => const _ToolsMenu(),
          tag: #tools,
        ),
      ),
    );
    final overflow = buttons.length >= 5;
    final negativeTab = _PromptTabPreviewTip(
      negative: true,
      child: GenTab(
        key: const Key('gen-tab-negative'),
        label: l.gen_negative,
        selected: p.negative,
        onTap: p.negativeSupported
            ? () => scope.actions.onNegativeTab(true)
            : null,
      ),
    );
    final tabs = Row(
      mainAxisSize: overflow ? MainAxisSize.min : MainAxisSize.max,
      spacing: 2,
      children: [
        Flexible(
          child: _PromptTabPreviewTip(
            negative: false,
            child: GenTab(
              key: const Key('gen-tab-positive'),
              label: l.gen_basePrompt,
              selected: !p.negative,
              onTap: () => scope.actions.onNegativeTab(false),
            ),
          ),
        ),
        if (overflow) negativeTab else Flexible(child: negativeTab),
        if (p.bridge case final b?) _Bridge(bridge: b),
      ],
    );
    if (!overflow) {
      return Row(
        spacing: 2,
        children: [
          Expanded(child: tabs),
          ...buttons,
          menu,
        ],
      );
    }
    const fixedTailWidth = 28 + 7 + 6; // Menu, divider and row gaps.
    return LayoutBuilder(
      builder: (context, box) => Row(
        spacing: 2,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.max(0, box.maxWidth - fixedTailWidth - 28),
            ),
            child: tabs,
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: _PromptToolsStrip(
                translationIndex: tools.translatePinned
                    ? (tools.palettePinned ? 1 : 0) + (tools.dockPinned ? 1 : 0)
                    : null,
                children: buttons,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 3),
            child: UiVSep(key: Key('gen-prompt-tools-divider'), height: 16),
          ),
          menu,
        ],
      ),
    );
  }
}

class _PromptToolsStrip extends StatefulWidget {
  const _PromptToolsStrip({required this.children, this.translationIndex});
  final List<Widget> children;
  final int? translationIndex;
  @override
  State<_PromptToolsStrip> createState() => _PromptToolsStripState();
}

class _PromptToolsStripState extends State<_PromptToolsStrip> {
  final _scroll = ScrollController();
  bool _left = false, _right = false;
  @override
  void initState() {
    super.initState();
    _scroll.addListener(_edges);
    WidgetsBinding.instance.addPostFrameCallback((_) => _edges());
  }

  @override
  void didUpdateWidget(covariant _PromptToolsStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _edges());
  }

  void _edges() {
    if (!mounted || !_scroll.hasClients) return;
    final left = _scroll.offset > 0.5;
    final right = _scroll.offset < _scroll.position.maxScrollExtent - 0.5;
    if (left != _left || right != _right) {
      setState(() {
        _left = left;
        _right = right;
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final widths = [
      for (var i = 0; i < widget.children.length; i++)
        i == widget.translationIndex ? 46.0 : 28.0,
    ];
    final overflow = widths.length >= 5;
    final desiredWidth = overflow
        ? widths.take(4).fold<double>(0, (total, value) => total + value) +
              widths[4] / 2 +
              8
        : widths.fold<double>(0, (total, value) => total + value) +
              (widths.length - 1) * 2;
    return LayoutBuilder(
      builder: (context, limits) {
        final width = math.min(desiredWidth, limits.maxWidth);
        return SizedBox(
          key: const Key('gen-prompt-tools-strip'),
          width: width,
          height: 28,
          child: Listener(
            onPointerSignal: (event) {
              if (event is! PointerScrollEvent ||
                  !_scroll.hasClients ||
                  _scroll.position.maxScrollExtent <= 0) {
                return;
              }
              GestureBinding.instance.pointerSignalResolver.register(event, (
                _,
              ) {
                final delta = event.scrollDelta.dx != 0
                    ? event.scrollDelta.dx
                    : event.scrollDelta.dy;
                _scroll.jumpTo(
                  (_scroll.offset + delta).clamp(
                    0.0,
                    _scroll.position.maxScrollExtent,
                  ),
                );
              });
            },
            child: ShaderMask(
              key: const Key('gen-prompt-tools-fade'),
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => LinearGradient(
                colors: [
                  _left ? Colors.transparent : Colors.white,
                  Colors.white,
                  Colors.white,
                  _right ? Colors.transparent : Colors.white,
                ],
                stops: [0, 12 / bounds.width, 1 - 12 / bounds.width, 1],
              ).createShader(bounds),
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(
                  context,
                ).copyWith(scrollbars: false),
                child: SingleChildScrollView(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 2,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < widget.children.length; i++)
                        SizedBox(
                          width: widths[i],
                          height: 28,
                          child: Center(child: widget.children[i]),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 仅订阅预览文本变化，避免打字时连带重建整个标题栏与工具按钮。
class _PromptTabPreviewTip extends StatelessWidget {
  const _PromptTabPreviewTip({required this.negative, required this.child});
  final bool negative;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = GenScope.of(context, GenAspect.promptPreview).data.prompt;
    final l = context.l10n;
    if (negative) {
      return _PreviewTip(
        sections: p.negativePreview,
        title: p.negativeSupported ? l.gen_finalNegative : l.gen_turboNegative,
        disabledHint: p.negativeSupported ? null : l.gen_turboNegative,
        child: child,
      );
    }
    return _PreviewTip(
      sections: p.positivePreview,
      title: l.gen_finalPositive,
      child: child,
    );
  }
}

/// 页签悬停：最终发出去的内容（主提示词 + 质量词 + 各角色……）。
class _PreviewTip extends StatelessWidget {
  const _PreviewTip({
    required this.sections,
    this.title,
    required this.child,
    this.disabledHint,
    this.preferAbove = false,
  });
  final List<GenPreviewSection> sections;
  final String? title;
  final bool preferAbove;
  final Widget child;
  final String? disabledHint;

  @override
  Widget build(BuildContext context) {
    if (disabledHint != null) {
      return Tooltip(message: disabledHint!, child: child);
    }
    if (sections.isEmpty) return child;
    final c = context.ui;
    return Tooltip(
      waitDuration: Duration(milliseconds: preferAbove ? 250 : 600),
      preferBelow: preferAbove ? false : null,
      ignorePointer: true,
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.tipBg,
        borderRadius: BorderRadius.circular(9),
      ),
      richMessage: TextSpan(
        style: UiText.sans(12, color: c.tipInk, height: 1.5),
        children: [
          if (title != null)
            TextSpan(
              text: title,
              style: UiText.sans(12, weight: FontWeight.w700, color: c.tipInk),
            ),
          for (final s in sections) ...[
            TextSpan(
              text:
                  '${title == null && s == sections.first ? '' : '\n'}${s.label}\n',
              style: UiText.sans(
                11,
                weight: FontWeight.w600,
                color: c.tipInk.withValues(alpha: .6),
                height: 1.9,
              ),
            ),
            TextSpan(text: s.text),
          ],
        ],
      ),
      child: child,
    );
  }
}

/// 桥接小图标（24 宽）：闲置弱色、工作中强调色、已同步绿、失败橙。
class _Bridge extends StatelessWidget {
  const _Bridge({required this.bridge});
  final GenBridge bridge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = switch (bridge.phase) {
      GenBridgePhase.working => theme.colorScheme.primary,
      GenBridgePhase.synced =>
        theme.brightness == Brightness.dark
            ? const Color(0xFF63D79C)
            : const Color(0xFF17965F),
      GenBridgePhase.failed => Colors.orange,
      GenBridgePhase.idle => theme.colorScheme.onSurfaceVariant.withValues(
        alpha: .55,
      ),
    };
    return Builder(
      builder: (context) => GenIb(
        key: const Key('gen-bridge'),
        plain: true,
        icon: Transform.translate(
          offset: const Offset(0, 1),
          child: BridgeLinkIcon(
            color: color,
            working: bridge.phase == GenBridgePhase.working,
          ),
        ),
        size: 24,
        width: 24,
        color: color,
        tooltip: bridge.label,
        onTap: () =>
            GenScope.read(context).actions.onOpenBridge(genRectOf(context)),
      ),
    );
  }
}

/// 翻译钮（原型 `.ibx`）：26 高、1px 描边、圆角 6；左半翻译 / 显示原文，右半箭头弹菜单。
class _Translate extends StatelessWidget {
  const _Translate();

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final scope = GenScope.of(context, GenAspect.promptHead);
    final t = scope.data.prompt.translate;
    final l = context.l10n;
    final open = scope.controller.popoverTag == #translate;
    final local = t.mode == PromptTranslationMode.inline;
    final tip = local
        ? (t.showing ? l.promptReading_hide : l.promptReading_show)
        : t.busy
        ? l.gen_translating
        : t.hasTranslations
        ? (t.showing
              ? l.gen_translateTapOriginal
              : l.gen_translateTapTranslated)
        : t.route == null
        ? l.gen_translateNeedsModel
        : l.gen_translateWith(t.route!);
    return Builder(
      builder: (context) => Container(
        key: const Key('gen-translate'),
        height: 26,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          border: Border.all(color: c.line),
          borderRadius: BorderRadius.circular(6),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Tooltip(
              message: tip,
              child: UiPressable(
                key: const Key('gen-translate-run'),
                onTap: local
                    ? scope.actions.onToggleTranslation
                    : t.busy
                    ? null
                    : () {
                        if (t.hasTranslations) {
                          scope.actions.onToggleTranslation();
                        } else if (t.route == null) {
                          scope.actions.onTranslationSettings();
                        } else {
                          scope.actions.onTranslate();
                        }
                      },
                builder: (context, hover) => Container(
                  height: 24,
                  padding: const EdgeInsets.only(left: 5, right: 1),
                  color: hover ? c.control : null,
                  alignment: Alignment.center,
                  child: TranslationIcon(
                    size: 17,
                    busy: !local && t.busy,
                    color: (!local && t.busy) || t.showing
                        ? c.accent
                        : (hover ? c.ink : c.muted),
                  ),
                ),
              ),
            ),
            UiPressable(
              key: const Key('gen-translate-menu'),
              onTap: () =>
                  _openMenu(context, genBelow(context, dy: 4, right: true)),
              builder: (context, hover) => Container(
                height: 24,
                padding: const EdgeInsets.only(left: 1, right: 3),
                color: hover || open ? c.control : null,
                alignment: Alignment.center,
                child: UiGlyph(UiGlyphs.chevronDown, size: 12, color: c.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static void _openMenu(BuildContext context, UiPopoverAnchor anchor) {
    final controller = GenScope.of(context, GenAspect.prompt).controller;
    Rect adjustmentAnchor() {
      var rect = genRectOf(context);
      context.visitAncestorElements((element) {
        if (element.widget.key == const Key('gen-prompt')) {
          rect = genRectOf(element);
          return false;
        }
        return true;
      });
      return rect;
    }

    controller.openPopover(anchor, (menuContext) {
      final scope = GenScope.of(menuContext, GenAspect.prompt);
      final t = scope.data.prompt.translate;
      final l = menuContext.l10n;
      return UiMenu(
        items: [
          if (scope.actions.onTranslationMode != null) ...[
            UiMenuItem(
              label: l.promptReading_mode,
              subtitle: l.promptReading_modeSubtitle,
              key: const Key('gen-translate-mode-inline'),
              glyph: UiGlyphs.list,
              checked: t.mode == PromptTranslationMode.inline,
              enabled: !t.busy,
              onTap: () => scope.actions.onTranslationMode!(
                PromptTranslationMode.inline,
              ),
            ),
            UiMenuItem(
              label: l.promptReading_blocks,
              subtitle: l.promptReading_blocksSubtitle,
              key: const Key('gen-translate-mode-blocks'),
              glyph: UiGlyphs.square,
              checked: t.mode == PromptTranslationMode.blocks,
              enabled: !t.busy,
              onTap: () => scope.actions.onTranslationMode!(
                PromptTranslationMode.blocks,
              ),
            ),
          ],
          if (t.mode == PromptTranslationMode.blocks) ...[
            UiMenuItem(
              key: const Key('gen-translate-adjust'),
              divider: scope.actions.onTranslationMode != null,
              label: l.gen_translateAdjust,
              subtitle: l.gen_translateAdjustSub,
              badge: uiNewBadge(context, 'translate.adjust', l.gen_menuNew),
              glyph: UiGlyphs.chat,
              enabled:
                  !t.busy &&
                  t.canAdjust &&
                  scope.actions.onTranslationAdjust != null,
              onTap: () =>
                  scope.actions.onTranslationAdjust?.call(adjustmentAnchor()),
            ),
            UiMenuItem(
              key: const Key('gen-translate-new'),
              label: l.gen_translateNew,
              glyph: UiGlyphs.retry,
              enabled: !t.busy && t.route != null,
              onTap: scope.actions.onTranslate,
            ),
            UiMenuItem(
              label: t.showing
                  ? l.gen_translateShowOriginal
                  : l.gen_translateShowTranslated,
              glyph: UiGlyphs.swap,
              enabled: !t.busy && t.hasTranslations,
              onTap: scope.actions.onToggleTranslation,
            ),
            UiMenuItem(
              key: const Key('gen-translate-clear'),
              label: l.gen_translateClearRestore,
              subtitle: l.gen_translateClearRestoreSub,
              badge: uiNewBadge(
                context,
                'translate.clearRestore',
                l.gen_menuNew,
              ),
              glyph: UiGlyphs.undo,
              enabled:
                  !t.busy &&
                  t.hasTranslations &&
                  scope.actions.onClearTranslations != null,
              onTap: () => scope.actions.onClearTranslations?.call(),
            ),
            UiMenuItem(
              label: l.gen_translateSettings,
              glyph: UiGlyphs.external,
              divider: true,
              trailing: t.route,
              onTap: scope.actions.onTranslationSettings,
            ),
          ],
          if (scope.slots.translationGuide != null)
            UiMenuItem(
              key: const Key('gen-translation-tutorial'),
              label: l.promptTranslation_tutorial,
              glyph: UiGlyphs.infoCircle,
              divider: true,
              onTap: () => scope.controller.openPopover(
                anchor,
                (guideContext) => UiPopoverSurface(
                  key: const Key('gen-translation-guide'),
                  width: 300,
                  padding: const EdgeInsets.all(10),
                  child: scope.slots.translationGuide!(
                    guideContext,
                    () => _openMenu(context, anchor),
                  ),
                ),
                tag: #translate,
              ),
            ),
        ],
        onClose: controller.closePopover,
        width: 280,
      );
    }, tag: #translate);
  }
}

/// “模块与开关”菜单：上面是可以钉在头部的工具（点了切钉住），下面是提示词设置开关；点了不收起。
class _ToolsMenu extends StatelessWidget {
  const _ToolsMenu();

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final scope = GenScope.of(context, GenAspect.prompt);
    final openSections =
        scope.sectionMenus?[GenEditorTarget.base(
          negative: scope.data.prompt.negative,
        )];
    final t = scope.data.prompt.tools;
    final l = context.l10n;
    Widget pinRow(
      Key key,
      Widget icon,
      String label,
      GenPromptTool tool,
      bool pinned,
    ) => UiPressable(
      key: key,
      onTap: () => scope.actions.onPromptTool(tool, !pinned),
      builder: (context, hover) => Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: hover ? c.control : null,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          spacing: 10,
          children: [
            SizedBox(width: 16, child: Center(child: icon)),
            Expanded(
              child: Text(label, style: UiText.sans(13, color: c.ink)),
            ),
            Tooltip(
              message: pinned ? l.gen_unpin : l.gen_pin,
              child: UiGlyph(
                UiGlyphs.pin,
                size: 14,
                filled: pinned,
                color: pinned ? c.accent : c.faint,
              ),
            ),
          ],
        ),
      ),
    );
    Widget switchRow(
      Key key,
      String label,
      String sub,
      GenPromptTool tool,
      bool on,
    ) => UiPressable(
      key: key,
      onTap: () => scope.actions.onPromptTool(tool, !on),
      builder: (context, hover) => Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
        decoration: BoxDecoration(
          color: hover ? c.control : null,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          spacing: 10,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: UiText.sans(13, color: c.ink)),
                  Text(
                    sub,
                    style: UiText.sans(11.5, color: c.muted, height: 1.35),
                  ),
                ],
              ),
            ),
            UiSwitch(value: on),
          ],
        ),
      ),
    );
    return UiPopoverSurface(
      width: 300,
      padding: const EdgeInsets.all(4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          UiPressable(
            key: const Key('gen-fullscreen'),
            onTap: () {
              scope.controller.closePopover();
              scope.controller.openFullscreen(
                GenEditorTarget.base(
                  negative: scope.data.prompt.negative,
                  fullscreen: true,
                ),
              );
            },
            builder: (context, hover) => Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: hover ? c.control : null,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Row(
                spacing: 10,
                children: [
                  SizedBox(
                    width: 16,
                    child: UiGlyph(UiGlyphs.expand, size: 15, color: c.muted),
                  ),
                  Text(l.gen_fullscreen, style: UiText.sans(13, color: c.ink)),
                ],
              ),
            ),
          ),
          if (openSections != null)
            Builder(
              builder: (button) => UiPressable(
                key: const Key('gen-sections'),
                onTap: () {
                  final anchor = genBelow(button, right: true, dy: 0);
                  scope.controller.closePopover();
                  openSections(anchor);
                },
                builder: (_, hover) => Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: hover ? c.control : null,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Row(
                    spacing: 10,
                    children: [
                      UiGlyph(UiGlyphs.list, size: 16, color: c.muted),
                      Expanded(
                        child: Text(
                          l.promptSection_add,
                          style: UiText.sans(13, color: c.ink),
                        ),
                      ),
                      UiGlyph(UiGlyphs.chevronRight, size: 14, color: c.muted),
                    ],
                  ),
                ),
              ),
            ),
          if (scope.actions.onToggleResourceWindow != null)
            const GenResourceWindowToggle(
              key: Key('gen-resource-windows'),
              menu: true,
            ),
          _MenuSection(l.gen_toolsPinned),
          pinRow(
            const Key('gen-pin-palette'),
            Icon(StudioIcons.promptBlockPalette, size: 14, color: c.muted),
            l.gen_toolPalette,
            GenPromptTool.palettePinned,
            t.palettePinned,
          ),
          pinRow(
            const Key('gen-pin-dock'),
            Icon(StudioIcons.promptBlocks, size: 15, color: c.muted),
            l.gen_toolDock,
            GenPromptTool.dockPinned,
            t.dockPinned,
          ),
          pinRow(
            const Key('gen-pin-translate'),
            Icon(Icons.translate, size: 15, color: c.muted),
            l.gen_toolTranslate,
            GenPromptTool.translatePinned,
            t.translatePinned,
          ),
          if (scope.actions.onToggleResourceWindow != null)
            pinRow(
              const Key('gen-pin-resources'),
              const GenResourceWindowIcon(),
              l.floating_open,
              GenPromptTool.resourceWindowsPinned,
              t.resourceWindowsPinned,
            ),
          if (scope.slots.agentToggle != null)
            pinRow(
              const Key('gen-pin-agent'),
              const AgentMark(),
              l.naiAgent_title,
              GenPromptTool.agentPinned,
              t.agentPinned,
            ),
          _MenuSection(l.gen_toolsSettings),
          switchRow(
            const Key('gen-switch-format'),
            l.gen_autoFormat,
            l.gen_autoFormatSub,
            GenPromptTool.autoFormat,
            t.autoFormat,
          ),
          switchRow(
            const Key('gen-switch-highlight'),
            l.gen_highlight,
            l.gen_highlightSub,
            GenPromptTool.highlight,
            t.highlight,
          ),
          switchRow(
            const Key('gen-switch-sd'),
            l.gen_sdConvert,
            l.gen_sdConvertSub,
            GenPromptTool.sdConvert,
            t.sdConvert,
          ),
          switchRow(
            const Key('gen-switch-related'),
            l.gen_related,
            l.gen_relatedSub,
            GenPromptTool.related,
            t.related,
          ),
        ],
      ),
    );
  }
}

class _MenuSection extends StatelessWidget {
  const _MenuSection(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Text(
        text,
        style: UiText.sans(11, weight: FontWeight.w600, color: c.faint),
      ),
    );
  }
}

/// 底部行（原型 `.pfoot`）：内边距 8 12 6、间距 4、11 号字。左透明背景（V5），右质量词 / 负面预设。
class _PromptFoot extends StatelessWidget {
  const _PromptFoot();

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final scope = GenScope.of(context, GenAspect.promptFoot);
    final p = scope.data.prompt;
    final l = context.l10n;
    final presets = p.negative ? p.ucPresets : p.qualityPresets;
    final current = p.negative ? p.ucPreset : p.qualityPreset;
    final label =
        presets.where((x) => x.id == current).firstOrNull?.label ??
        l.gen_presetNone;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Row(
        spacing: 4,
        children: [
          if (p.transparent case final on?) _Transparent(on: on),
          const Spacer(),
          Builder(
            builder: (context) {
              final hint = p.presetHint;
              return _PreviewTip(
                preferAbove: true,
                sections: [
                  if (hint != null && scope.controller.popoverTag != #preset)
                    hint,
                ],
                child: UiPressable(
                  key: const Key('gen-preset'),
                  onTap: presets.isEmpty
                      ? null
                      : () => scope.controller.openMenu(
                          genAbove(context, dy: 4, right: true),
                          [
                            for (final x in presets)
                              UiMenuItem(
                                label: x.label,
                                trailing: x.detail,
                                checked: x.id == current,
                                onTap: () => p.negative
                                    ? scope.actions.onUcPreset(x.id)
                                    : scope.actions.onQualityPreset(x.id),
                              ),
                          ],
                          tag: #preset,
                          width: 220,
                        ),
                  builder: (context, hover) => Row(
                    spacing: 4,
                    children: [
                      Text(
                        '${p.negative ? l.gen_ucPreset : l.gen_qualityPreset}: $label',
                        style: UiText.sans(
                          11,
                          color: hover ? c.ink : GenFormat.ink55(c),
                        ),
                      ),
                      UiGlyph(UiGlyphs.chevronDown, size: 11, color: c.muted),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// 透明背景开关（原型 `.chunk`）：14 方棋盘格 + 关 × / 开 ✓。
class _Transparent extends StatelessWidget {
  const _Transparent({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final scope = GenScope.of(context, GenAspect.promptFoot);
    final l = context.l10n;
    return Tooltip(
      message: on ? l.gen_transparentOn : l.gen_transparentOff,
      child: UiPressable(
        key: const Key('gen-transparent'),
        onTap: () => scope.actions.onTransparentChanged(!on),
        builder: (context, hover) => Row(
          spacing: 4,
          children: [
            Container(
              width: 14,
              height: 14,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                border: on ? Border.all(color: c.accent) : null,
              ),
              child: CustomPaint(
                painter: _Checker(
                  a: c.control,
                  b: Color.lerp(c.control, c.ink, .12)!,
                ),
              ),
            ),
            UiGlyph(
              on ? UiGlyphs.check : UiGlyphs.close,
              size: 11,
              strokeWidth: on ? 2.4 : 1.8,
              color: on ? c.accent : (hover ? c.ink : c.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _Checker extends CustomPainter {
  const _Checker({required this.a, required this.b});
  final Color a;
  final Color b;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = a);
    final s = size.width / 4;
    final p = Paint()..color = b;
    for (var y = 0; y < 4; y++) {
      for (var x = 0; x < 4; x++) {
        if ((x + y).isOdd) {
          canvas.drawRect(Rect.fromLTWH(x * s, y * s, s, s), p);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_Checker old) => old.a != a || old.b != b;
}

/// 全屏编辑：大面板里放同一块编辑器（最宽 960、高到窗口的 86%）。
/// 顶栏：标题 + 正 / 负面分段（角色卡显示角色名）、清空、关闭；
/// 中间编辑区留足边距；底栏：用量条 + token 数 + Esc 提示。
class GenFullscreenEditor extends StatelessWidget {
  const GenFullscreenEditor({super.key, required this.target});
  final GenEditorTarget target;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final scope = GenScope.of(context, GenAspect.prompt);
    final l = context.l10n;
    final data = scope.data;
    final ch = target.character;
    final negative =
        data.prompt.negativeSupported &&
        (ch == null ? data.prompt.negative : target.negative);
    final t = ch == null
        ? GenEditorTarget.base(negative: negative, fullscreen: true)
        : GenEditorTarget.character(ch, negative: negative, fullscreen: true);
    final tokens = ch == null
        ? data.prompt.tokens
        : (negative
              ? data.characters!.list[ch].negativeTokens
              : data.characters!.list[ch].positiveTokens);
    final size = MediaQuery.sizeOf(context);
    final ratio = tokens.limit <= 0 ? 0.0 : tokens.used / tokens.limit;
    final tokenColor = ratio > 1
        ? c.error
        : ratio > .9
        ? c.warn
        : c.muted;
    final title = ch == null
        ? l.gen_basePrompt
        : data.characters!.list[ch].name ?? l.gen_characterN(ch + 1);
    return UiPopoverSurface(
      key: const Key('gen-fullscreen-editor'),
      width: (size.width - 96).clamp(560.0, 960.0),
      radius: 14,
      child: SizedBox(
        height: size.height * .86,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 56,
              padding: const EdgeInsets.only(left: 20, right: 12),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.line)),
              ),
              child: Row(
                spacing: 10,
                children: [
                  UiGlyph(UiGlyphs.expand, size: 15, color: c.muted),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        15,
                        weight: FontWeight.w600,
                        color: c.ink,
                        height: 1.2,
                      ),
                    ),
                  ),
                  if (ch == null && data.prompt.negativeSupported)
                    UiSegmented<bool>(
                      key: const Key('gen-fullscreen-tabs'),
                      values: const [false, true],
                      selected: negative,
                      height: 28,
                      itemPadding: 12,
                      labelOf: (v) => v ? l.gen_negative : l.gen_positive,
                      onChanged: scope.actions.onNegativeTab,
                    )
                  else if (ch != null && data.prompt.negativeSupported)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: c.control,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        negative ? l.gen_negative : l.gen_positive,
                        style: UiText.sans(12, color: c.muted, height: 1.2),
                      ),
                    ),
                  if (ch == null && scope.sectionMenus != null)
                    Builder(
                      builder: (button) => UiIconBox(
                        key: const Key('gen-fullscreen-sections'),
                        glyph: UiGlyphs.list,
                        tooltip: l.promptSection_add,
                        onTap: () => scope.sectionMenus?[t]?.call(
                          genBelow(button, right: true),
                        ),
                      ),
                    ),
                  UiIconBox(
                    key: Key('gen-clear-$t'),
                    glyph: UiGlyphs.trash,
                    tooltip: l.gen_clear,
                    onTap: () => scope.actions.onClearPrompt(t),
                  ),
                  UiIconBox(
                    key: const Key('gen-fullscreen-close'),
                    glyph: UiGlyphs.close,
                    tooltip: '${l.gen_close} (Esc)',
                    onTap: scope.controller.closeDialog,
                  ),
                ],
              ),
            ),
            Expanded(
              child: GenEditorArea(
                target: t,
                padding: const EdgeInsets.fromLTRB(28, 20, 28, 20),
              ),
            ),
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(
                color: c.control.withValues(alpha: .45),
                border: Border(top: BorderSide(color: c.line)),
              ),
              child: Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: GenTokenBar(
                      key: const Key('gen-fullscreen-tokens'),
                      tokens: tokens,
                      margin: EdgeInsets.zero,
                    ),
                  ),
                  Text(
                    '${tokens.used} / ${tokens.limit}',
                    key: const Key('gen-fullscreen-count'),
                    style: UiText.mono(12, color: tokenColor, height: 1.2),
                  ),
                  Container(width: 1, height: 14, color: c.line),
                  Row(
                    spacing: 6,
                    children: [
                      const UiKeycap('Esc'),
                      Text(
                        l.gen_close,
                        style: UiText.sans(12, color: c.muted, height: 1.2),
                      ),
                    ],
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
