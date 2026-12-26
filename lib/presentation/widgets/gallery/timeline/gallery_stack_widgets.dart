import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../../../../core/utils/localization_extension.dart';
import '../../../providers/canvas_settings_provider.dart';
import '../../../providers/gallery_stacks_provider.dart';
import '../../../providers/local_gallery_provider.dart';
import '../../../ui/kit/app_visibility_scope.dart';
import '../../../ui/kit/ui_glyph.dart';
import '../../../utils/internal_drag_protocol.dart';
import '../gallery_stack_controls.dart';
import 'gallery_stack_layout.dart';

String _count(BuildContext c, GalleryStack g) {
  final n = g.members.length;
  return c.l10n.localGallery_groupImageCount(n, '$n');
}

class _Glass extends StatelessWidget {
  const _Glass(this.glyph, this.label, this.onTap);
  final String glyph, label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 25,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        decoration: BoxDecoration(
          color: const Color(0xA51A1919),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            UiGlyph(glyph, size: 14, color: Colors.white),
            const SizedBox(width: 4),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.white,
                fontWeight: FontWeight.w600,
                height: 1,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class StackCoverTile extends ConsumerWidget {
  const StackCoverTile({
    super.key,
    required this.group,
    required this.expanded,
    this.onPrewarm,
    required this.child,
  });
  final GalleryStack? group;
  final bool expanded;
  final VoidCallback? onPrewarm;
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = group;
    if (g == null) return child;
    final colors = Theme.of(context).colorScheme;
    final color = colors.onSurface;
    final reducedMotion =
        ref.watch(canvasReducedMotionNotifierProvider) ||
        MediaQuery.disableAnimationsOf(context);
    final duration = reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 160);
    final Widget tile = Stack(
      fit: StackFit.expand,
      children: [
        for (final i in [2, 1])
          Positioned(
            left: i * 5.0,
            right: i * 5.0,
            top: 4.0 - i * 2,
            height: 12,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: expanded ? 0 : 1,
                duration: duration,
                curve: Curves.easeOutCubic,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: i == 1 ? 0.38 : .21),
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
              ),
            ),
          ),
        AnimatedPadding(
          padding: EdgeInsets.only(top: expanded ? 0 : 5),
          duration: duration,
          curve: Curves.easeOutCubic,
          child: Stack(
            fit: StackFit.expand,
            children: [
              child,
              if (expanded)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: colors.outline.withValues(alpha: 0.72),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        AnimatedPositioned(
          top: expanded ? 7 : 12,
          right: 7,
          duration: duration,
          curve: Curves.easeOutCubic,
          child: Tooltip(
            message: expanded
                ? context.l10n.galleryStackCollapse
                : context.l10n.galleryStackExpand,
            child: _Glass(
              expanded ? UiGlyphs.chevronUp : galleryStackGlyph,
              '${g.members.length}',
              () => ref.read(galleryStacksProvider).toggle(g.id),
            ),
          ),
        ),
      ],
    );
    // 无论展开还是收起都保持完全一致的外层包装结构，避免切换 expanded 时重建封面 LocalImageCard 状态。
    return MouseRegion(
      opaque: false,
      onEnter: (_) {
        if (!expanded) onPrewarm?.call();
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          if (!expanded) onPrewarm?.call();
        },
        child: tile,
      ),
    );
  }
}

/// 融合 B 抽屉外壳：2px 单色像素滴落 × 倒三角锚标（━ ▾ ━）× 四角取景框（┌ ┐ └ ┘），
/// 含静置微呼吸（3s 静默 + 620ms 单颗淡像素滴落）与主动收起逆向上吸特效。
///
/// 顶部/底部像素绘制拆为固定高度的小块 `CustomPaint`，避免超大千图图组分配整高图层。
class StackDrawerShell extends ConsumerStatefulWidget {
  const StackDrawerShell({
    super.key,
    required this.frame,
    required this.closing,
    required this.closeProgress,
    required this.reducedMotion,
    required this.animatingHeight,
    required this.children,
  });

  final StackFrame frame;
  final bool closing;

  /// 收起进度 0..1（0 刚起收，1 收完），仅 `closing == true` 时有效。
  final double closeProgress;
  final bool reducedMotion;
  final bool animatingHeight;
  final List<Widget> children;

  @override
  ConsumerState<StackDrawerShell> createState() => _StackDrawerShellState();
}

class _StackDrawerShellState extends ConsumerState<StackDrawerShell>
    with TickerProviderStateMixin {
  static const _openFxDuration = Duration(milliseconds: 420);
  static const _breatheDuration = Duration(milliseconds: 620);
  static const _breatheInterval = Duration(milliseconds: 3000);

  late final AnimationController _openFx;
  late final AnimationController _breatheCtrl;
  Timer? _breatheTimer;
  ValueListenable<bool>? _visibility;
  bool _tickerEnabled = true;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _openFx = AnimationController(vsync: this, duration: _openFxDuration)
      ..addStatusListener(_onOpenFxStatus);
    _breatheCtrl = AnimationController(vsync: this, duration: _breatheDuration)
      ..addStatusListener(_onBreatheStatus);

    if (widget.reducedMotion || widget.closing) {
      _openFx.value = 1;
    } else {
      _openFx.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    final nextVis = AppVisibilityScope.maybeOf(context);
    if (!identical(nextVis, _visibility)) {
      _visibility?.removeListener(_syncBreatheLifecycle);
      _visibility = nextVis;
      _visibility?.addListener(_syncBreatheLifecycle);
    }
    _syncBreatheLifecycle();
  }

  @override
  void didUpdateWidget(StackDrawerShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.closing && !oldWidget.closing) {
      _stopBreathe();
      _openFx.stop();
    } else if (!widget.closing && oldWidget.closing) {
      if (widget.reducedMotion) {
        _openFx.value = 1;
      } else {
        _openFx.forward(from: 0);
      }
    }
    if (widget.reducedMotion != oldWidget.reducedMotion) {
      if (widget.reducedMotion) {
        _openFx.value = 1;
        _stopBreathe();
      } else {
        _syncBreatheLifecycle();
      }
    }
  }

  bool get _canBreathe {
    if (!mounted || widget.reducedMotion || widget.closing) return false;
    if (_openFx.isAnimating) return false;
    if (!(_visibility?.value ?? true)) return false;
    if (!_tickerEnabled) return false;
    return true;
  }

  void _onOpenFxStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _syncBreatheLifecycle();
    }
  }

  void _onBreatheStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _breatheCtrl.reset();
      _scheduleNextBreathe();
    }
  }

  void _syncBreatheLifecycle() {
    if (!_canBreathe) {
      _stopBreathe();
      return;
    }
    if (!_breatheCtrl.isAnimating && _breatheTimer == null) {
      _scheduleNextBreathe();
    }
  }

  void _scheduleNextBreathe() {
    _breatheTimer?.cancel();
    if (!_canBreathe) return;
    _breatheTimer = Timer(_breatheInterval, () {
      _breatheTimer = null;
      if (!_canBreathe) return;
      _breatheCtrl.forward(from: 0);
    });
  }

  void _stopBreathe() {
    _breatheTimer?.cancel();
    _breatheTimer = null;
    if (_breatheCtrl.isAnimating || _breatheCtrl.value != 0) {
      _breatheCtrl.stop();
      _breatheCtrl.value = 0;
    }
  }

  @override
  void dispose() {
    _visibility?.removeListener(_syncBreatheLifecycle);
    _breatheTimer?.cancel();
    _openFx.dispose();
    _breatheCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final colors = theme.colorScheme;
    final l = context.l10n;
    final f = widget.frame;
    final closing = widget.closing;
    final closeFrac = closing ? widget.closeProgress.clamp(0.0, 1.0) : 0.0;
    final ink = dark ? const Color(0xFFEDEDED) : const Color(0xFF171717);
    final baseFillAlpha = dark ? 0.025 : 0.022;
    final flipLeft = (f.bounds.width - f.anchorRelX) < 62 && f.anchorRelX > 62;

    final Widget content = Stack(
      clipBehavior: widget.animatingHeight ? Clip.hardEdge : Clip.none,
      children: [
        // 1) 抽屉微衬底（无整圈边框，不分配离屏 saveLayer）
        if (f.bounds.height > stackJunctionHeight)
          Positioned(
            key: ValueKey('stack-drawer-backdrop:${f.group.id}'),
            left: 0,
            right: 0,
            top: stackJunctionHeight,
            bottom: 0,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _openFx,
                builder: (_, __) {
                  final openMs = widget.reducedMotion
                      ? 999.0
                      : _openFx.value * _openFxDuration.inMilliseconds;
                  final alphaScale = closing
                      ? (1.0 - closeFrac / 0.72).clamp(0.0, 1.0)
                      : (openMs / 120.0).clamp(0.0, 1.0);
                  if (alphaScale <= 0.005) return const SizedBox.shrink();
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      color: (dark ? Colors.white : Colors.black).withValues(
                        alpha: baseFillAlpha * alphaScale,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  );
                },
              ),
            ),
          ),

        // 2) 成员卡片层：展开/静置/收起保持同构包装，避免收起首帧或中途重开时重建卡片；
        //    静置态 Clip.none + opacity 1.0 均零额外裁剪与 saveLayer 开销。
        Positioned.fill(
          key: ValueKey('stack-drawer-tiles:${f.group.id}'),
          child: ClipRect(
            clipBehavior: (widget.animatingHeight || closing)
                ? Clip.hardEdge
                : Clip.none,
            child: Opacity(
              opacity: closing ? (1.0 - closeFrac * 1.45).clamp(0.0, 1.0) : 1.0,
              child: Stack(clipBehavior: Clip.none, children: widget.children),
            ),
          ),
        ),

        // 3) 顶部连接带像素动效 + 上方两枚像素角框（┌ ┐），固定 34px 高度
        Positioned(
          key: ValueKey('stack-drawer-top-fx:${f.group.id}'),
          left: 0,
          right: 0,
          top: 0,
          height: stackJunctionHeight + 14,
          child: IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: Listenable.merge([_openFx, _breatheCtrl]),
                builder: (_, __) => CustomPaint(
                  key: ValueKey('stack-drawer-fx:${f.group.id}'),
                  painter: _StackTopPixelPainter(
                    ink: ink,
                    anchorRelX: f.anchorRelX,
                    openMs: widget.reducedMotion
                        ? 999.0
                        : _openFx.value * _openFxDuration.inMilliseconds,
                    breathe: widget.reducedMotion ? 0.0 : _breatheCtrl.value,
                    closing: closing,
                    closeFrac: closeFrac,
                    hovered: _hovered && !closing,
                    reducedMotion: widget.reducedMotion,
                    visibleBoxHeight: math.max(
                      0.0,
                      f.bounds.height - stackJunctionHeight,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),

        // 4) 底部两枚像素角框（└ ┘），固定 12px 高度紧贴 live 底边
        if (f.bounds.height >= stackJunctionHeight + 16)
          Positioned(
            key: ValueKey('stack-drawer-bottom-corners:${f.group.id}'),
            left: 0,
            right: 0,
            bottom: 0,
            height: 12,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _openFx,
                builder: (_, __) => CustomPaint(
                  painter: _StackBottomCornersPainter(
                    ink: ink,
                    openMs: widget.reducedMotion
                        ? 999.0
                        : _openFx.value * _openFxDuration.inMilliseconds,
                    closing: closing,
                    closeFrac: closeFrac,
                    hovered: _hovered && !closing,
                  ),
                ),
              ),
            ),
          ),

        // 5) 连接带右上角低调微按钮（^ 收起 + ... 菜单；与靠右锚点冲突时自动切左上角）
        if (!closing && f.bounds.height >= stackJunctionHeight)
          Positioned(
            key: ValueKey('stack-drawer-actions:${f.group.id}'),
            top: 0,
            left: flipLeft ? 2 : null,
            right: flipLeft ? null : 2,
            height: stackJunctionHeight,
            child: AnimatedOpacity(
              opacity: _hovered ? 1.0 : 0.56,
              duration: widget.reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 140),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Tooltip(
                    message: '${l.common_collapse} (Esc)',
                    child: InkWell(
                      key: ValueKey('stack-drawer-collapse:${f.group.id}'),
                      onTap: () =>
                          ref.read(galleryStacksProvider).toggle(f.group.id),
                      borderRadius: BorderRadius.circular(5),
                      child: SizedBox(
                        width: 22,
                        height: 20,
                        child: Center(
                          child: UiGlyph(
                            UiGlyphs.chevronUp,
                            size: 13,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  StackActionsMenu(
                    group: f.group,
                    trigger: (open) => Tooltip(
                      message: l.galleryStackTitle,
                      child: InkWell(
                        key: ValueKey('stack-drawer-menu:${f.group.id}'),
                        onTap: open,
                        borderRadius: BorderRadius.circular(5),
                        child: SizedBox(
                          width: 22,
                          height: 20,
                          child: Center(
                            child: UiGlyph(
                              UiGlyphs.more,
                              size: 14,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );

    return MouseRegion(
      opaque: false,
      onEnter: (_) {
        if (!closing && !_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: IgnorePointer(ignoring: closing, child: content),
    );
  }
}

double _pxSnap(double v) => (v / 2.0).round() * 2.0;

double _stepEase(double t, int steps) =>
    (t.clamp(0.0, 1.0) * steps).floor() / steps;

double _cornerAlpha({
  required double openMs,
  required bool closing,
  required double closeFrac,
  required bool hovered,
}) {
  if (closing) {
    return 0.44 * (1.0 - closeFrac * 1.25).clamp(0.0, 1.0);
  }
  final t = ((openMs - 70.0) / 170.0).clamp(0.0, 1.0);
  final k = _stepEase(t, 7);
  final flash = (t > 0 && t < 1) ? math.sin(t * math.pi) * 0.36 : 0.0;
  final hoverBoost = hovered ? 0.22 : 0.0;
  return (0.36 + hoverBoost + flash) * k;
}

class _StackTopPixelPainter extends CustomPainter {
  const _StackTopPixelPainter({
    required this.ink,
    required this.anchorRelX,
    required this.openMs,
    required this.breathe,
    required this.closing,
    required this.closeFrac,
    required this.hovered,
    required this.reducedMotion,
    required this.visibleBoxHeight,
  });

  final Color ink;
  final double anchorRelX;
  final double openMs;
  final double breathe;
  final bool closing;
  final double closeFrac;
  final bool hovered;
  final bool reducedMotion;
  final double visibleBoxHeight;

  static const double _p = 2.0;
  static const double _arm = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    if (w < 24) return;
    final topY = _pxSnap(stackJunctionHeight);
    final ax = _pxSnap(anchorRelX).clamp(12.0, math.max(12.0, w - 12.0));
    final hoverBoost = hovered ? 0.22 : 0.0;
    final paint = Paint()..isAntiAlias = false;

    void put(double x, double y, double a, [double rw = _p, double rh = _p]) {
      if (a <= 0.008) return;
      paint.color = ink.withValues(alpha: a.clamp(0.0, 1.0));
      canvas.drawRect(
        Rect.fromLTWH(x.roundToDouble(), y.roundToDouble(), rw, rh),
        paint,
      );
    }

    // 1) 顶部两枚像素取景角框（┌ ┐）
    final cAlpha = _cornerAlpha(
      openMs: openMs,
      closing: closing,
      closeFrac: closeFrac,
      hovered: hovered,
    );
    if (cAlpha > 0.01 && visibleBoxHeight >= _arm) {
      // Top-left ┌
      put(0, topY, cAlpha, _arm, _p);
      put(0, topY, cAlpha, _p, _arm);
      // Top-right ┐
      put(w - _arm, topY, cAlpha, _arm, _p);
      put(w - _p, topY, cAlpha, _p, _arm);
    }

    void drawTriCore(double a) {
      if (a <= 0.01) return;
      final base = topY - 10;
      for (var dx = -4.0; dx <= 4.0; dx += 2.0) {
        put(ax + dx - 1, base, a * 0.55);
      }
      for (var dx = -2.0; dx <= 2.0; dx += 2.0) {
        put(ax + dx - 1, base + 2, a * 0.80);
      }
      put(ax - 1, base + 4, a);
    }

    void drawFlankTicks(double spreadDist, double a, [double widthPx = 6.0]) {
      if (a <= 0.01 || spreadDist < 4.0) return;
      final lx = _pxSnap(ax - spreadDist - widthPx / 2);
      final rx = _pxSnap(ax + spreadDist - widthPx / 2);
      if (lx >= 10) put(lx, topY, a, widthPx, _p);
      if (rx + widthPx <= w - 10) put(rx, topY, a, widthPx, _p);
    }

    if (!closing) {
      // 2) 展开像素滴落溅散（0..420ms，减弱动画跳过）
      if (!reducedMotion && openMs < 420.0) {
        const drops = [
          (delay: 0.0, vx: -20.0, lift: 5.0, primary: true),
          (delay: 0.0, vx: 20.0, lift: 5.0, primary: true),
          (delay: 32.0, vx: -38.0, lift: 4.0, primary: false),
          (delay: 38.0, vx: 38.0, lift: 4.0, primary: false),
          (delay: 68.0, vx: -12.0, lift: 3.0, primary: false),
          (delay: 74.0, vx: 12.0, lift: 3.0, primary: false),
        ];
        for (final d in drops) {
          final dt = (openMs - d.delay) / 290.0;
          if (dt <= 0 || dt >= 1) continue;
          final q = _stepEase(dt, 10);
          double x, y, a;
          if (q < 0.36) {
            final f = q / 0.36;
            x = ax - 1;
            y = _pxSnap((topY - 2) * f);
            a = d.primary ? 0.94 : 0.72;
            if (d.primary && y >= 4) put(x, y - 2, 0.34);
          } else {
            final s = (q - 0.36) / 0.64;
            x = ax - 1 + _pxSnap(d.vx * s);
            y = topY - 2 - _pxSnap(math.sin(s * math.pi) * d.lift);
            a = (d.primary ? 0.88 : 0.68) * (1.0 - s);
          }
          if (x >= 2 && x <= w - 4) put(x, y, a);
        }
      }

      // 3) 顶部两小横（━   ━）：由滴落撞击从中心推出
      final flankT = reducedMotion
          ? 1.0
          : ((openMs - 75.0) / 165.0).clamp(0.0, 1.0);
      if (flankT > 0) {
        final s = reducedMotion
            ? 1.0
            : _stepEase(1.0 - math.pow(1.0 - flankT, 2).toDouble(), 7);
        final dist = 4.0 + 12.0 * s;
        final impactGlow = (!reducedMotion && openMs < 320.0)
            ? math.sin(flankT * math.pi) * 0.40
            : 0.0;
        drawFlankTicks(dist, 0.38 + hoverBoost + impactGlow);
      }

      // 4) 中心 3 层像素倒三角锚标（▾）
      final coreT = reducedMotion
          ? 1.0
          : ((openMs - 115.0) / 145.0).clamp(0.0, 1.0);
      if (coreT > 0) {
        final coreGlow = (!reducedMotion && openMs < 340.0)
            ? math.sin(coreT * math.pi) * 0.32
            : 0.0;
        final coreA =
            (0.46 + hoverBoost + coreGlow) *
            (reducedMotion ? 1.0 : _stepEase(coreT, 6));
        drawTriCore(coreA);
      }

      // 5) 静置微呼吸：每隔 ~3s 落一颗极淡 2px 像素点穿过锚标
      if (!reducedMotion && breathe > 0.0 && breathe < 1.0) {
        final f = _stepEase(breathe, 6);
        final y = _pxSnap((topY - 2) * f);
        put(ax - 1, y, 0.80 * math.sin(f * math.pi));
      }
    } else if (!reducedMotion) {
      // 主动收起：倒三角消散 → 两小横合拢 → 像素逆重力向上吸回封面底边 → 终点轻闪熄灭
      if (closeFrac < 0.36) {
        drawTriCore(0.55 * (1.0 - closeFrac / 0.36));
      }
      if (closeFrac < 0.52) {
        final t = _stepEase(closeFrac / 0.48, 6);
        final dist = 16.0 * (1.0 - t) + 3.0 * t;
        final fw = math.max(2.0, _pxSnap(6.0 * (1.0 - t * 0.5)));
        drawFlankTicks(dist, (0.52 + 0.34 * t) * (1.0 - t * 0.35), fw);
      }
      const particles = [
        (delay: 0.02, startX: -22.0, lift: 3.0),
        (delay: 0.02, startX: 22.0, lift: 3.0),
        (delay: 0.12, startX: -12.0, lift: 2.0),
        (delay: 0.12, startX: 12.0, lift: 2.0),
        (delay: 0.22, startX: 0.0, lift: 0.0),
      ];
      for (final pt in particles) {
        final dt = (closeFrac - pt.delay) / 0.66;
        if (dt <= 0 || dt >= 1) continue;
        final q = _stepEase(dt, 9);
        double x, y, a;
        if (q < 0.35 && pt.startX != 0) {
          final f = q / 0.35;
          x = ax - 1 + _pxSnap(pt.startX * (1.0 - f));
          y = topY - 2 - _pxSnap(math.sin(f * math.pi) * pt.lift);
          a = 0.72 * (0.45 + 0.55 * f);
        } else {
          final f = pt.startX == 0 ? q : (q - 0.35) / 0.65;
          x = ax - 1;
          y = topY - 2 - _pxSnap((topY - 2) * f);
          a = 0.90 * (1.0 - f * 0.25);
          if (y + 2 <= topY) put(x, y + 2, a * 0.35);
        }
        if (x >= 0 && x <= w - _p) put(x, y, a);
      }
      if (closeFrac >= 0.62 && closeFrac <= 0.96) {
        final f = (closeFrac - 0.62) / 0.34;
        final flashA = math.sin(f * math.pi) * 0.92;
        put(ax - 1, 0, flashA);
        if (f < 0.65) {
          put(ax - 3, 0, flashA * 0.45);
          put(ax + 1, 0, flashA * 0.45);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_StackTopPixelPainter old) =>
      old.ink != ink ||
      old.anchorRelX != anchorRelX ||
      old.openMs != openMs ||
      old.breathe != breathe ||
      old.closing != closing ||
      old.closeFrac != closeFrac ||
      old.hovered != hovered ||
      old.reducedMotion != reducedMotion ||
      old.visibleBoxHeight != visibleBoxHeight;
}

class _StackBottomCornersPainter extends CustomPainter {
  const _StackBottomCornersPainter({
    required this.ink,
    required this.openMs,
    required this.closing,
    required this.closeFrac,
    required this.hovered,
  });

  final Color ink;
  final double openMs;
  final bool closing;
  final double closeFrac;
  final bool hovered;

  static const double _p = 2.0;
  static const double _arm = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w < _arm * 2 + 4 || h < _arm) return;
    final a = _cornerAlpha(
      openMs: openMs,
      closing: closing,
      closeFrac: closeFrac,
      hovered: hovered,
    );
    if (a <= 0.01) return;
    final paint = Paint()
      ..isAntiAlias = false
      ..color = ink.withValues(alpha: a.clamp(0.0, 1.0));
    // Bottom-left └
    canvas.drawRect(Rect.fromLTWH(0, h - _p, _arm, _p), paint);
    canvas.drawRect(Rect.fromLTWH(0, h - _arm, _p, _arm), paint);
    // Bottom-right ┘
    canvas.drawRect(Rect.fromLTWH(w - _arm, h - _p, _arm, _p), paint);
    canvas.drawRect(Rect.fromLTWH(w - _p, h - _arm, _p, _arm), paint);
  }

  @override
  bool shouldRepaint(_StackBottomCornersPainter old) =>
      old.ink != ink ||
      old.openMs != openMs ||
      old.closing != closing ||
      old.closeFrac != closeFrac ||
      old.hovered != hovered;
}

/// 极简吸顶条：仅在多行大组向下滚动、封面离开视口后浮现，不再在抽屉顶部常驻冗长文字栏。
class StackBar extends ConsumerWidget {
  const StackBar({super.key, required this.group});
  final GalleryStack group;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n, theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Row(
        children: [
          UiGlyph(galleryStackGlyph, color: colors.onSurface, size: 15),
          const SizedBox(width: 7),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    _count(context, group),
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
                if (group.partial) ...[
                  const SizedBox(width: 8),
                  Text(
                    l.galleryStackPartial,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          InkWell(
            onTap: () => ref.read(galleryStacksProvider).toggle(group.id),
            borderRadius: BorderRadius.circular(5),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                children: [
                  UiGlyph(
                    UiGlyphs.chevronUp,
                    color: colors.onSurfaceVariant,
                    size: 14,
                  ),
                  const SizedBox(width: 4),
                  Text(l.common_collapse, style: theme.textTheme.labelMedium),
                  const SizedBox(width: 7),
                  Text(
                    'Esc',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),
          StackActionsMenu(group: group),
        ],
      ),
    );
  }
}

class StackStickyHeaders extends StatelessWidget {
  const StackStickyHeaders({
    super.key,
    required this.display,
    required this.scroll,
    this.pendingOffset,
    this.closingDrawerId,
  });
  final GalleryStackLayout display;
  final ScrollController scroll;
  final double? Function()? pendingOffset;
  final String? closingDrawerId;
  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: AnimatedBuilder(
      animation: scroll,
      builder: (context, _) {
        final y = display.layout.headerHeight;
        final offset =
            pendingOffset?.call() ?? (scroll.hasClients ? scroll.offset : 0.0);
        final current = display.frames.values
            .where(
              (f) =>
                  f.group.id != closingDrawerId &&
                  f.bounds.height >=
                      stackJunctionHeight + stackStickyBarHeight &&
                  f.bounds.top + stackJunctionHeight < offset + y &&
                  f.bounds.bottom >= offset + y + stackStickyBarHeight,
            )
            .firstOrNull;
        if (current == null) return const SizedBox.shrink();
        return Stack(
          children: [
            Positioned(
              left: current.bounds.left,
              top: y,
              width: current.bounds.width,
              height: stackStickyBarHeight,
              child: StackBar(
                key: ValueKey('sticky-bar:${current.group.id}'),
                group: current.group,
              ),
            ),
          ],
        );
      },
    ),
  );
}

class StackDropPlan {
  StackDropPlan(this.paths, this.cover, this.destination);
  final Set<String> paths;
  final String cover;
  final String? destination;

  static StackDropPlan? resolve({
    required Object? data,
    required String target,
    required GalleryStack? group,
    required GalleryTimeline timeline,
  }) {
    final source = galleryInternalDragPathFromLocalData(data);
    final paths = galleryInternalDragPathsFromLocalData(data)?.toSet();
    if (source == null ||
        paths == null ||
        source == target ||
        paths.any((p) => timeline.indexOfPath(p) < 0)) {
      return null;
    }
    // A selected target forms exactly the selection. An unselected stack
    // accepts new members and keeps its own cover.
    if (paths.contains(target)) {
      if (paths.length < 2 ||
          group != null && group.paths.toSet().containsAll(paths)) {
        return null;
      }
      return StackDropPlan(paths, target, null);
    }
    if (group != null) {
      final members = group.paths.toSet();
      if (members.containsAll(paths)) return null;
      return StackDropPlan({...members, ...paths}, group.cover.path, group.id);
    }
    return StackDropPlan({...paths, target}, target, null);
  }
}

class GalleryStackDropRegion extends ConsumerStatefulWidget {
  const GalleryStackDropRegion({
    super.key,
    required this.display,
    required this.scroll,
    required this.enabled,
    required this.child,
  });
  final GalleryStackLayout display;
  final ScrollController scroll;
  final bool enabled;
  final Widget child;
  @override
  ConsumerState<GalleryStackDropRegion> createState() =>
      _GalleryStackDropRegionState();
}

class _GalleryStackDropRegionState
    extends ConsumerState<GalleryStackDropRegion> {
  static const _window = MethodChannel('com.nailauncher/window_control');
  Timer? _timer;
  Timer? _wheelPause;
  Offset? _point;
  Object? _data;
  (Rect, bool, int)? _target;

  Future<void> _relayWheel(bool active) async {
    if (!Platform.isWindows) return;
    try {
      await _window.invokeMethod<bool>('setGalleryDragWheel', active);
    } on MissingPluginException {
      // Non-runner hosts can still supply normal Flutter wheel events.
    }
  }

  void _track(MonitorDropOverEvent event) {
    final data = event.session.items.firstOrNull?.localData;
    if (!widget.enabled ||
        !event.isInside ||
        !isGalleryInternalDragLocalData(data)) {
      _clear();
      return;
    }
    if (_point == null) {
      widget.scroll.addListener(_refreshTarget);
      unawaited(_relayWheel(true));
    }
    _point = event.position.local;
    _data = data;
    _timer ??= Timer.periodic(const Duration(milliseconds: 24), _pan);
  }

  void _refreshTarget() {
    final point = _point;
    if (point != null) _hit(point, _data);
  }

  void _wheel(PointerSignalEvent event) {
    if (_point == null ||
        event is! PointerScrollEvent ||
        event.scrollDelta.dy == 0 ||
        !widget.scroll.hasClients) {
      return;
    }
    // The wheel takes precedence over edge panning. Let the inner scrollable
    // handle it first, then cover non-scrollable overlays such as day headers.
    _wheelPause?.cancel();
    _wheelPause = Timer(
      const Duration(milliseconds: 240),
      () => _wheelPause = null,
    );
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (_point != null && widget.scroll.hasClients) {
        widget.scroll.position.pointerScroll(event.scrollDelta.dy);
      }
    });
  }

  @override
  void didUpdateWidget(GalleryStackDropRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scroll != widget.scroll || !widget.enabled) {
      _stopTracking(oldWidget.scroll);
      _target = null;
    }
  }

  void _stopTracking(ScrollController scroll) {
    if (_point != null) {
      scroll.removeListener(_refreshTarget);
      unawaited(_relayWheel(false));
    }
    _timer?.cancel();
    _timer = null;
    _wheelPause?.cancel();
    _wheelPause = null;
    _point = null;
    _data = null;
  }

  @override
  void dispose() {
    _stopTracking(widget.scroll);
    super.dispose();
  }

  void _clear() {
    _stopTracking(widget.scroll);
    if (mounted && _target != null) setState(() => _target = null);
  }

  StackDropPlan? _hit(Offset point, Object? data) {
    if (!mounted || !widget.enabled || !widget.scroll.hasClients) return null;
    final display = widget.display;
    final offset = widget.scroll.offset;
    final index = display.layout.indexAt(point.translate(0, offset));
    StackDropPlan? plan;
    (Rect, bool, int)? next;
    if (index != null && point.dy >= display.layout.headerHeight) {
      final path = display.entries[index].path;
      final group = stackFor(ref, path);
      plan = StackDropPlan.resolve(
        data: data,
        target: path,
        group: group,
        timeline: ref.read(localGalleryNotifierProvider).timeline,
      );
      if (plan != null) {
        final rect = display.layout.tiles[index];
        next = (
          rect.translate(0, -offset),
          plan.destination != null,
          plan.paths.length,
        );
      }
    }
    if (next != _target) setState(() => _target = next);
    return plan;
  }

  void _pan(Timer timer) {
    final p = _point;
    if (!mounted || !widget.scroll.hasClients || p == null) {
      timer.cancel();
      return;
    }
    final position = widget.scroll.position;
    if (_wheelPause != null) return;
    final delta = p.dy < 45
        ? -12
        : p.dy > position.viewportDimension - 45
        ? 12
        : 0;
    if (delta == 0) return;
    final y = (position.pixels + delta).clamp(0.0, position.maxScrollExtent);
    if (y == position.pixels) return;
    widget.scroll.jumpTo(y);
  }

  @override
  Widget build(BuildContext context) {
    // A DropRegion is left even over the source itself or a gap. Keep the
    // wheel active across those gaps without accepting an invalid merge.
    return DropMonitor(
      formats: const [],
      onDropOver: _track,
      onDropLeave: (_) => _clear(),
      onDropEnded: (_) => _clear(),
      child: Listener(onPointerSignal: _wheel, child: _dropRegion(context)),
    );
  }

  Widget _dropRegion(BuildContext context) {
    final l = context.l10n, theme = Theme.of(context);
    final target = _target;
    return DropRegion(
      formats: const [],
      hitTestBehavior: HitTestBehavior.opaque,
      onDropOver: (event) {
        final data = event.session.items.firstOrNull?.localData;
        if (!widget.enabled || !isGalleryInternalDragLocalData(data)) {
          return DropOperation.none;
        }
        return _hit(event.position.local, data) == null
            ? DropOperation.none
            : DropOperation.copy;
      },
      onPerformDrop: (event) async {
        final plan = _hit(
          event.position.local,
          event.session.items.firstOrNull?.localData,
        );
        _clear();
        if (plan == null) return;
        await applyStackEdit(
          context,
          ref,
          ref
              .read(galleryStacksProvider)
              .merge(plan.paths, plan.cover, destination: plan.destination),
        );
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (target != null)
            Positioned.fromRect(
              rect: target.$1,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: theme.colorScheme.primary,
                      width: 2.5,
                    ),
                    color: theme.colorScheme.primary.withValues(alpha: .2),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Container(
                        margin: const EdgeInsets.all(6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${target.$2 ? l.galleryStackAdd : l.galleryStackMerge} · ${target.$3}',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
