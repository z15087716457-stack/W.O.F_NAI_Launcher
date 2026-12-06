import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_preview_image.dart';
import '../kit/ui_text.dart';
import 'gen_contract.dart';
import 'gen_format.dart';
import 'gen_header.dart';
import 'gen_page.dart';
import 'gen_parts.dart';

/// 折叠态悬浮迷你功能岛（方案 C2 精简版）的外壳：
/// 44 宽、圆角 14、烟熏毛玻璃（开启动态通道且非高对比度时）+ 细边 + 软投影。
class _DockShell extends StatelessWidget {
  const _DockShell({required this.child});

  final Widget child;

  static const double width = 44;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final hasChannel =
        GenScope.of(context, GenAspect.layout).slots.panelBackdrop != null;
    final highContrast = MediaQuery.highContrastOf(context);
    final glass = hasChannel && !highContrast;
    final radius = BorderRadius.circular(14);
    final borderColor = glass
        ? (c.dark
              ? Colors.white.withValues(alpha: .12)
              : Colors.black.withValues(alpha: .10))
        : c.line;
    final fill = glass
        ? c.bg.withValues(alpha: c.dark ? .80 : .88)
        : (c.dark ? c.raised : c.bg);

    final inner = Container(
      width: width,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: radius,
        border: Border.all(color: borderColor),
      ),
      child: child,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: GenFormat.shadow(c),
            blurRadius: 22,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: glass
            ? BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: inner,
              )
            : inner,
      ),
    );
  }
}

class _DockSep extends StatelessWidget {
  const _DockSep();

  @override
  Widget build(BuildContext context) => Container(
    width: 22,
    height: 1,
    margin: const EdgeInsets.symmetric(vertical: 1),
    color: context.ui.line,
  );
}

class _DockIconButton extends StatelessWidget {
  const _DockIconButton({
    super.key,
    required this.glyph,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.glyphSize = 15,
  });

  final String glyph;
  final String tooltip;
  final VoidCallback? onTap;
  final bool active;
  final double glyphSize;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Tooltip(
      message: tooltip,
      child: UiPressable(
        onTap: onTap,
        builder: (context, hover) => Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: active
                ? c.accent.withValues(alpha: .16)
                : hover && onTap != null
                ? c.hover
                : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          alignment: Alignment.center,
          child: UiGlyph(
            glyph,
            size: glyphSize,
            strokeWidth: 1.9,
            color: active
                ? c.accent
                : onTap == null
                ? c.faint
                : hover
                ? c.ink
                : c.muted,
          ),
        ),
      ),
    );
  }
}

/// 简短模型代号（用于 32px 窄浮岛徽标）。
String shortModelCode(GenModel model) {
  final id = model.id.toLowerCase();
  final curated = id.contains('curated');
  if (id.contains('diffusion-5') || id.contains('furry-5')) {
    return curated ? 'N5C' : 'N5';
  }
  if (id.contains('diffusion-4-5') || id.contains('4-5')) {
    return curated ? '4.5C' : '4.5';
  }
  if (id.contains('diffusion-4')) return curated ? 'V4C' : 'V4';
  if (id.contains('diffusion-3') || id.contains('furry-3')) return 'V3';
  if (id.contains('diffusion-2')) return 'V2';
  if (id.contains('safe-diffusion') || id.contains('nai-diffusion')) {
    return 'V1';
  }
  final name = model.name.trim();
  if (name.length <= 4) return name.toUpperCase();
  return name.substring(0, 3).toUpperCase();
}

/// 左侧折叠浮岛（C2 精简版）：4 个独立微操作，零重复入口。
/// 1. 展开左栏  2. 当前模型徽标（点开右侧直弹模型菜单）
/// 3. 锁定 / 随机种子切换  4. 一键生成 / 停止（含进度环）
class GenLeftCollapsedDock extends StatelessWidget {
  const GenLeftCollapsedDock({super.key, required this.onExpand});

  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return _DockShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          _DockIconButton(
            key: const Key('gen-left-expand'),
            glyph: GenGlyphs.panelLeftOpen,
            glyphSize: 16,
            tooltip: '${l.gen_expand} · ${l.gen_params}',
            onTap: onExpand,
          ),
          const _DockSep(),
          const _DockModelButton(),
          const _DockSeedButton(),
          const _DockSep(),
          const _DockGenerateButton(),
        ],
      ),
    );
  }
}

class _DockModelButton extends StatelessWidget {
  const _DockModelButton();

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final scope = GenScope.of(context, GenAspect.header);
    final model = scope.data.currentModel;
    final open = scope.controller.popoverTag == #model;
    final code = shortModelCode(model);
    return Tooltip(
      message: context.l10n.gen_switchModelTip(model.name),
      child: Builder(
        builder: (btnCtx) => UiPressable(
          key: const Key('gen-dock-model'),
          onTap: () => scope.controller.openPopover(
            genBeside(btnCtx, dx: 12),
            (_) => const GenModelMenu(),
            tag: #model,
          ),
          builder: (context, hover) => Container(
            width: 32,
            height: 28,
            decoration: BoxDecoration(
              color: hover || open ? c.hover : c.control,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: hover || open ? c.accent : c.line,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Text(
                  code,
                  maxLines: 1,
                  style: UiText.sans(
                    code.length >= 4 ? 9.5 : 10.5,
                    weight: FontWeight.w800,
                    color: hover || open ? c.accent : c.ink,
                  ),
                ),
                Positioned(
                  right: 3,
                  bottom: 3,
                  child: Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      border: Border(
                        right: BorderSide(
                          color: (hover || open ? c.accent : c.muted)
                              .withValues(alpha: .7),
                          width: 1.2,
                        ),
                        bottom: BorderSide(
                          color: (hover || open ? c.accent : c.muted)
                              .withValues(alpha: .7),
                          width: 1.2,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DockSeedButton extends StatelessWidget {
  const _DockSeedButton();

  @override
  Widget build(BuildContext context) {
    final scope = GenScope.of(context, GenAspect.params);
    final pinned = scope.data.params.seedPinned;
    final l = context.l10n;
    return _DockIconButton(
      key: const Key('gen-dock-seed'),
      glyph: pinned ? UiGlyphs.lock : GenGlyphs.lockOpen,
      active: pinned,
      tooltip: pinned ? l.gen_seedUnpinTip : l.gen_seedPinTip,
      onTap: () => scope.actions.onSeedPinned(!pinned),
    );
  }
}

class _DockGenerateButton extends StatelessWidget {
  const _DockGenerateButton();

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final scope = GenScope.of(context, GenAspect.generate);
    final g = scope.data.generate;
    final l = context.l10n;
    final running = g.state == GenRunState.generating;
    final ready = g.state == GenRunState.ready;
    final cooling = g.state == GenRunState.cooldown;
    final onTap = switch (g.state) {
      GenRunState.ready => scope.actions.onGenerate,
      GenRunState.generating => scope.actions.onStop,
      _ => null,
    };
    final cost = g.cost;
    final tip = switch (g.state) {
      GenRunState.generating => l.gen_stop,
      GenRunState.cooldown => l.gen_cooldown(g.cooldown),
      GenRunState.blocked => g.blocked ?? g.label,
      GenRunState.ready =>
        cost != null && cost > 0 ? '${g.label} · $cost Anlas' : g.label,
    };

    return Tooltip(
      message: tip,
      child: UiPressable(
        key: const Key('gen-dock-generate'),
        onTap: onTap,
        builder: (context, hover) {
          final bg = ready
              ? (hover ? Color.lerp(c.brand, Colors.white, .08)! : c.brand)
              : (running && hover ? c.hover : c.control);
          final fg = ready
              ? c.onBrand
              : (running ? c.ink : c.faint);
          return Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(9),
              border: running
                  ? Border.all(color: c.accent.withValues(alpha: .75))
                  : null,
              boxShadow: ready
                  ? [
                      BoxShadow(
                        color: c.brand.withValues(alpha: .36),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            alignment: Alignment.center,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (running)
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      value: g.progress?.clamp(0.0, 1.0),
                      strokeWidth: 2,
                      color: c.accent,
                      backgroundColor: c.line,
                    ),
                  ),
                if (running)
                  UiGlyph(UiGlyphs.stop, size: 10, filled: true, color: fg)
                else if (cooling)
                  UiGlyph(UiGlyphs.clock, size: 15, color: fg)
                else
                  UiGlyph(
                    GenGlyphs.sparkle,
                    size: 16,
                    filled: true,
                    color: fg,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 右侧历史折叠浮岛：展开钮 + 总数读数 + 最近 4 张可点微缩略图。
class GenHistoryCollapsedDock extends StatelessWidget {
  const GenHistoryCollapsedDock({super.key, required this.onExpand});

  final VoidCallback onExpand;

  static const int maxThumbs = 4;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final historyScope = GenScope.of(context, GenAspect.history);
    final history = historyScope.data.history;
    final focusedTileId = GenScope.of(
      context,
      GenAspect.canvasTile,
    ).data.canvas.info?.tileId;
    final now = historyScope.data.now ?? DateTime.now();

    final recent = <(GenHistoryImage image, DateTime time)>[];
    for (final batch in history.batches) {
      for (final img in batch.images) {
        recent.add((img, batch.time));
        if (recent.length >= maxThumbs) break;
      }
      if (recent.length >= maxThumbs) break;
    }

    return _DockShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          _DockIconButton(
            key: const Key('gen-history-expand'),
            glyph: GenGlyphs.panelRightOpen,
            glyphSize: 16,
            tooltip: '${l.gen_expand} · ${l.gen_history}',
            onTap: onExpand,
          ),
          if (history.total > 0)
            Text(
              '${history.total}',
              style: UiText.mono(10, weight: FontWeight.w700, color: c.muted),
            ),
          if (recent.isNotEmpty) ...[
            const _DockSep(),
            for (final (img, time) in recent)
              _DockThumbButton(
                key: Key('gen-dock-thumb-${img.id}'),
                image: img,
                active: focusedTileId == img.id,
                tooltip: _thumbTip(context, time, now),
                onTap: () => historyScope.actions.onFocusTile(img.id),
              ),
          ],
        ],
      ),
    );
  }

  static String _thumbTip(BuildContext context, DateTime time, DateTime now) {
    final day = GenFormat.day(context, time, now);
    final clock = GenFormat.clock(time);
    return day == null ? clock : '$day $clock';
  }
}

class _DockThumbButton extends StatelessWidget {
  const _DockThumbButton({
    super.key,
    required this.image,
    required this.active,
    required this.tooltip,
    required this.onTap,
  });

  final GenHistoryImage image;
  final bool active;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Tooltip(
      message: tooltip,
      child: UiPressable(
        onTap: onTap,
        builder: (context, hover) => AnimatedScale(
          scale: hover ? 1.07 : 1.0,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 140),
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: active
                    ? c.accent
                    : hover
                    ? c.strong
                    : c.line,
                width: active ? 1.8 : 1,
              ),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: c.accent.withValues(alpha: .28),
                        blurRadius: 6,
                      ),
                    ]
                  : null,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6.5),
              child: UiPreviewImage(
                image: image.thumb,
                width: 32,
                height: 32,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
