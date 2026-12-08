import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_text.dart';
import 'nav_contract.dart';

/// B1 · 晶釉双面翻牌工作区切换令牌（星芒画框 × 羽毛钢笔）。
///
/// - 收起态（48px 导航栏）：38×38 纯图标单格令牌，彻底无文字；悬停微侧倾并浮现折角提示点。
/// - 展开态（236px 面板）：同款 3D Y 轴翻牌条，带定制图标、工作区名与右侧切换提示。
/// - 点击或按 `Ctrl+Shift+M` 均触发 460ms 弹性 Y 轴 180° 翻转 + 斜向镜面扫光。
class NavWorkspaceFlipSwitch extends StatefulWidget {
  const NavWorkspaceFlipSwitch({
    super.key,
    required this.mode,
    required this.onToggle,
    this.expanded = false,
    this.reducedMotion = false,
    this.tipsEnabled = true,
  });

  final NavWorkspaceMode mode;
  final ValueChanged<NavWorkspaceMode>? onToggle;
  final bool expanded;
  final bool reducedMotion;
  final bool tipsEnabled;

  @override
  State<NavWorkspaceFlipSwitch> createState() => _NavWorkspaceFlipSwitchState();
}

class _NavWorkspaceFlipSwitchState extends State<NavWorkspaceFlipSwitch>
    with TickerProviderStateMixin {
  late final AnimationController _flipCtrl;
  late final AnimationController _hoverCtrl;
  late final AnimationController _sheenCtrl;
  late final Animation<double> _flipAnim;
  var _hover = false;
  var _focus = false;

  @override
  void initState() {
    super.initState();
    _flipCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
      value: widget.mode == NavWorkspaceMode.text ? 1.0 : 0.0,
    );
    _flipAnim = CurvedAnimation(
      parent: _flipCtrl,
      curve: const Cubic(0.32, 1.38, 0.64, 1.0),
      reverseCurve: const Cubic(0.32, 1.38, 0.64, 1.0).flipped,
    );
    _hoverCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    );
    _sheenCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
  }

  @override
  void didUpdateWidget(covariant NavWorkspaceFlipSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode) {
      final target = widget.mode == NavWorkspaceMode.text ? 1.0 : 0.0;
      final reduce =
          widget.reducedMotion || MediaQuery.disableAnimationsOf(context);
      if (reduce) {
        _flipCtrl.value = target;
      } else {
        _flipCtrl.animateTo(target);
        _sheenCtrl.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _flipCtrl.dispose();
    _hoverCtrl.dispose();
    _sheenCtrl.dispose();
    super.dispose();
  }

  void _setHover(bool value) {
    if (_hover == value) return;
    _hover = value;
    final reduce =
        widget.reducedMotion || MediaQuery.disableAnimationsOf(context);
    if (reduce) {
      _hoverCtrl.value = value ? 1.0 : 0.0;
    } else if (value) {
      _hoverCtrl.forward();
    } else {
      _hoverCtrl.reverse();
    }
  }

  void _triggerToggle() {
    final next = widget.mode == NavWorkspaceMode.image
        ? NavWorkspaceMode.text
        : NavWorkspaceMode.image;
    widget.onToggle?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final targetLabel = widget.mode == NavWorkspaceMode.image
        ? l.navShell_workspace_text
        : l.navShell_workspace_image;
    final tooltip = widget.tipsEnabled
        ? '${l.navShell_workspace_switchTip} → $targetLabel (Ctrl+Shift+M)'
        : '';

    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 300),
      child: Semantics(
        button: true,
        label: l.navShell_workspace_switchTip,
        value: widget.mode == NavWorkspaceMode.image
            ? l.navShell_workspace_image
            : l.navShell_workspace_text,
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowFocusHighlight: (v) => setState(() => _focus = v),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                _triggerToggle();
                return null;
              },
            ),
          },
          child: MouseRegion(
            onEnter: (_) => _setHover(true),
            onExit: (_) => _setHover(false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _triggerToggle,
              child: AnimatedBuilder(
                animation: Listenable.merge([
                  _flipAnim,
                  _hoverCtrl,
                  _sheenCtrl,
                ]),
                builder: (context, _) {
                  final flipT = _flipAnim.value;
                  final hoverT = Curves.easeOutCubic.transform(
                    _hoverCtrl.value,
                  );
                  final baseAngle = flipT * math.pi;
                  final showingBack = baseAngle > math.pi / 2;
                  // 悬停时向当前面的反方向微侧倾 16°，带 1.04 微放大
                  final tiltSign = showingBack ? -1.0 : 1.0;
                  final hoverTilt =
                      (widget.expanded ? 0.08 : 0.28) * hoverT * tiltSign;
                  final totalAngle = baseAngle + hoverTilt;
                  final displayAngle = showingBack
                      ? totalAngle - math.pi
                      : totalAngle;
                  final scale = 1.0 + (widget.expanded ? 0.012 : 0.04) * hoverT;

                  final matrix = Matrix4.identity()
                    ..setEntry(3, 2, 0.0022)
                    ..rotateY(displayAngle)
                    ..multiply(Matrix4.diagonal3Values(scale, scale, 1.0));

                  return Transform(
                    alignment: Alignment.center,
                    transform: matrix,
                    child: _buildFace(
                      context,
                      c: c,
                      isTextFace: showingBack,
                      hoverT: hoverT,
                      sheenT: _sheenCtrl.isAnimating ? _sheenCtrl.value : -1,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFace(
    BuildContext context, {
    required UiColors c,
    required bool isTextFace,
    required double hoverT,
    required double sheenT,
  }) {
    final l = context.l10n;
    final fg = c.ink.withValues(alpha: (c.dark ? .84 : .80) + hoverT * .16);
    final isFlipping = sheenT >= 0;

    // 收起态：常态完全无外框/无底色/无阴影，避免与顶部「鳄」头像形成双圆角方块堆叠；
    // 仅在悬停、聚焦或翻转瞬间呈现与侧栏一致的极轻柔和底色与扫光。
    if (!widget.expanded) {
      final plateAlpha = isFlipping
          ? (c.dark ? .10 : .07)
          : hoverT * (c.dark ? .10 : .06);
      final plateColor = plateAlpha > 0.001
          ? (c.dark
                ? Colors.white.withValues(alpha: plateAlpha)
                : Colors.black.withValues(alpha: plateAlpha))
          : Colors.transparent;

      return Container(
        width: 38,
        height: 36,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          color: plateColor,
          border: _focus
              ? Border.all(color: c.ink.withValues(alpha: .55), width: 1.4)
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: NavWorkspaceGlyph(
                  mode: isTextFace
                      ? NavWorkspaceMode.text
                      : NavWorkspaceMode.image,
                  size: 20,
                  color: fg,
                ),
              ),
              if (hoverT > 0.01)
                Positioned(
                  right: 5,
                  bottom: 5,
                  child: Opacity(
                    opacity: (hoverT * 0.65).clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: 0.55 + 0.45 * hoverT,
                      child: Container(
                        width: 3.5,
                        height: 3.5,
                        decoration: BoxDecoration(
                          color: c.ink,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                ),
              if (isFlipping)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _SpecularSheenPainter(
                        progress: Curves.easeOutCubic.transform(sheenT),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    // 展开态（236px 面板）：轻盈无重框的行内切换条，融入侧栏层级。
    final expandedBg = hoverT > 0.01
        ? Color.lerp(c.control, c.hover, hoverT)!
        : c.control.withValues(alpha: c.dark ? .65 : .75);

    return Container(
      width: double.infinity,
      height: 34,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: expandedBg,
        border: _focus
            ? Border.all(color: c.ink.withValues(alpha: .55), width: 1.4)
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  NavWorkspaceGlyph(
                    mode: isTextFace
                        ? NavWorkspaceMode.text
                        : NavWorkspaceMode.image,
                    size: 18,
                    color: fg,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      isTextFace
                          ? l.navShell_workspace_text
                          : l.navShell_workspace_image,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        12.5,
                        weight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.swap_horiz_rounded,
                    size: 15,
                    color: c.muted.withValues(alpha: .72 + hoverT * .28),
                  ),
                ],
              ),
            ),
            if (isFlipping)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _SpecularSheenPainter(
                      progress: Curves.easeOutCubic.transform(sheenT),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SpecularSheenPainter extends CustomPainter {
  const _SpecularSheenPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final dx = (progress * 2.4 - 0.7) * size.width;
    final rect = Rect.fromLTWH(dx - size.width * 0.45, 0, size.width * 0.9, size.height);
    final paint = Paint()
      ..shader = LinearGradient(
        begin: const Alignment(-0.8, -0.5),
        end: const Alignment(0.8, 0.5),
        colors: [
          Colors.white.withValues(alpha: 0),
          Colors.white.withValues(alpha: .36),
          Colors.white.withValues(alpha: 0),
        ],
      ).createShader(rect);
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _SpecularSheenPainter old) =>
      old.progress != progress;
}

/// 定制矢量工作区图标（图标组 1：星芒画框 × 羽毛钢笔）。
class NavWorkspaceGlyph extends StatelessWidget {
  const NavWorkspaceGlyph({
    super.key,
    required this.mode,
    required this.size,
    required this.color,
  });

  final NavWorkspaceMode mode;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _WorkspaceGlyphPainter(mode: mode, color: color),
    );
  }
}

class _WorkspaceGlyphPainter extends CustomPainter {
  const _WorkspaceGlyphPainter({required this.mode, required this.color});

  final NavWorkspaceMode mode;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.85 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (mode == NavWorkspaceMode.image) {
      // 1) 缺角画框（右上留空给四芒星）
      final frame = Path()
        ..moveTo(13 * s, 3 * s)
        ..lineTo(6 * s, 3 * s)
        ..arcToPoint(
          Offset(3 * s, 6 * s),
          radius: Radius.circular(3 * s),
          clockwise: false,
        )
        ..lineTo(3 * s, 18 * s)
        ..arcToPoint(
          Offset(6 * s, 21 * s),
          radius: Radius.circular(3 * s),
          clockwise: false,
        )
        ..lineTo(18 * s, 21 * s)
        ..arcToPoint(
          Offset(21 * s, 18 * s),
          radius: Radius.circular(3 * s),
          clockwise: false,
        )
        ..lineTo(21 * s, 12 * s);
      canvas.drawPath(frame, stroke);

      // 2) 山峦/构图折线
      final ridge = Path()
        ..moveTo(3.4 * s, 16.2 * s)
        ..lineTo(8.2 * s, 11.2 * s)
        ..lineTo(12.2 * s, 15.2 * s)
        ..lineTo(15.2 * s, 12.2 * s)
        ..lineTo(20.4 * s, 17.4 * s);
      canvas.drawPath(ridge, stroke);

      // 3) 右上实心四芒星（AI 生成创作识别符号）
      final cx = 18.4 * s;
      final cy = 6.1 * s;
      final rOut = 3.9 * s;
      final rIn = 1.05 * s;
      final star = Path()
        ..moveTo(cx, cy - rOut)
        ..lineTo(cx + rIn, cy - rIn)
        ..lineTo(cx + rOut, cy)
        ..lineTo(cx + rIn, cy + rIn)
        ..lineTo(cx, cy + rOut)
        ..lineTo(cx - rIn, cy + rIn)
        ..lineTo(cx - rOut, cy)
        ..lineTo(cx - rIn, cy - rIn)
        ..close();
      canvas.drawPath(star, Paint()..color = color);
    } else {
      // 羽毛钢笔（Quill Feather，呼应 NovelAI 经典文学符号）
      final plume = Path()
        ..moveTo(20.24 * s, 12.24 * s)
        ..arcToPoint(
          Offset(11.75 * s, 3.75 * s),
          radius: Radius.circular(6 * s),
          clockwise: false,
        )
        ..lineTo(5 * s, 10.5 * s)
        ..lineTo(5 * s, 19 * s)
        ..lineTo(13.5 * s, 19 * s)
        ..close();
      canvas.drawPath(plume, stroke);

      // 笔杆斜轴
      canvas.drawLine(Offset(16 * s, 8 * s), Offset(2.2 * s, 21.8 * s), stroke);
      // 羽脉横刻
      canvas.drawLine(Offset(17.5 * s, 15 * s), Offset(9 * s, 15 * s), stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _WorkspaceGlyphPainter old) =>
      old.mode != mode || old.color != color;
}

/// P3 · Bayer 4×4 有序抖动反重力像素流体基座（48px 导航栏工作区切换专用）。
///
/// 垫于 [NavWorkspaceFlipSwitch] 底层，从底部分隔像素基线向上翻涌并完整穿透图标背面，
/// 在顶缘无痕淡出；随图像/文字模式切换平滑过渡棱镜流彩并触发上涌脉冲波。
/// 在 `reducedMotion` 或系统关闭动画时优雅定格为静态点阵边界，不启动循环 Ticker。
class NavWorkspaceFluidDock extends StatefulWidget {
  const NavWorkspaceFluidDock({
    super.key,
    required this.mode,
    required this.child,
    this.reducedMotion = false,
  });

  final NavWorkspaceMode mode;
  final Widget child;
  final bool reducedMotion;

  @override
  State<NavWorkspaceFluidDock> createState() => _NavWorkspaceFluidDockState();
}

class _NavWorkspaceFluidDockState extends State<NavWorkspaceFluidDock>
    with TickerProviderStateMixin {
  AnimationController? _clock;
  late final AnimationController _modeCtrl;
  late final AnimationController _pulseCtrl;
  bool _still = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _modeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
      value: widget.mode == NavWorkspaceMode.text ? 1.0 : 0.0,
    );
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
      value: 1.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still =
        widget.reducedMotion || MediaQuery.disableAnimationsOf(context);
    if (!_initialized || still != _still) {
      _initialized = true;
      _still = still;
      _syncClock();
    }
  }

  @override
  void didUpdateWidget(covariant NavWorkspaceFluidDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    final still =
        widget.reducedMotion || MediaQuery.disableAnimationsOf(context);
    if (still != _still) {
      _still = still;
      _syncClock();
    }
    if (oldWidget.mode != widget.mode) {
      final target = widget.mode == NavWorkspaceMode.text ? 1.0 : 0.0;
      if (_still) {
        _modeCtrl.value = target;
        _pulseCtrl.value = 1.0;
      } else {
        _modeCtrl.animateTo(target, curve: Curves.easeOutCubic);
        _pulseCtrl.forward(from: 0);
      }
    }
  }

  void _syncClock() {
    if (_still) {
      _clock?.stop();
    } else {
      _clock ??= AnimationController(
        vsync: this,
        duration: const Duration(seconds: 60),
      );
      if (!_clock!.isAnimating) {
        _clock!.repeat();
      }
    }
  }

  @override
  void dispose() {
    _clock?.dispose();
    _modeCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final listenables = <Listenable>[
      _modeCtrl,
      _pulseCtrl,
      if (_clock != null) _clock!,
    ];
    return SizedBox(
      width: double.infinity,
      height: 58,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: Listenable.merge(listenables),
                builder: (context, _) {
                  final t = _still ? 1.35 : (_clock?.value ?? 0.0) * 60.0;
                  final pt = _pulseCtrl.value;
                  final pulse = !_still && pt < 1.0
                      ? math.sin(pt * math.pi) * math.exp(-pt * 1.4)
                      : 0.0;
                  return CustomPaint(
                    painter: _BayerFluidDividerPainter(
                      time: t,
                      modeLerp: _modeCtrl.value,
                      pulse: pulse,
                      dark: c.dark,
                    ),
                  );
                },
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

class _BayerFluidDividerPainter extends CustomPainter {
  const _BayerFluidDividerPainter({
    required this.time,
    required this.modeLerp,
    required this.pulse,
    required this.dark,
  });

  final double time;
  final double modeLerp;
  final double pulse;
  final bool dark;

  static const List<List<double>> _bayer4 = [
    [0.5 / 16, 8.5 / 16, 2.5 / 16, 10.5 / 16],
    [12.5 / 16, 4.5 / 16, 14.5 / 16, 6.5 / 16],
    [3.5 / 16, 11.5 / 16, 1.5 / 16, 9.5 / 16],
    [15.5 / 16, 7.5 / 16, 13.5 / 16, 5.5 / 16],
  ];

  static Color _lerpColor(Color a, Color b, double t) =>
      Color.lerp(a, b, t.clamp(0.0, 1.0))!;

  Color _samplePrismColor(double u, double xNorm) {
    final img1 = dark ? const Color(0xFF2E88FF) : const Color(0xFF1862E6);
    final img2 = dark ? const Color(0xFF38E8DC) : const Color(0xFF0EA5A4);
    final img3 = dark ? const Color(0xFFA88AFF) : const Color(0xFF7C3AED);
    final txt1 = dark ? const Color(0xFFF8A634) : const Color(0xFFCA7210);
    final txt2 = dark ? const Color(0xFFFF727C) : const Color(0xFFDC4456);
    final txt3 = dark ? const Color(0xFFFFE29A) : const Color(0xFFBA8018);

    final c1 = _lerpColor(img1, txt1, modeLerp);
    final c2 = _lerpColor(img2, txt2, modeLerp);
    final c3 = _lerpColor(img3, txt3, modeLerp);
    final shift = (xNorm * 0.5 + 0.5) * 0.55 + u * 0.45;
    return shift < 0.5
        ? _lerpColor(c1, c2, shift * 2.0)
        : _lerpColor(c2, c3, (shift - 0.5) * 2.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 6 || h <= 8) return;

    const step = 2.0;
    const dotSize = 1.6;
    final baseY = h - 4.0;
    final cx = w * 0.5;
    final paint = Paint()..style = PaintingStyle.fill;

    var row = 0;
    for (var py = 2.0; py < baseY; py += step, row++) {
      final u = (baseY - py) / (baseY - 2.0);
      final topFade = u > 0.80 ? (1.0 - u) / 0.20 : 1.0;
      var col = 0;
      for (var px = 2.0; px < w - 2.0; px += step, col++) {
        final xNorm = (px - cx) / (w * 0.48);
        final radial = (1.0 - xNorm * xNorm * 0.82).clamp(0.0, 1.0);
        if (radial <= 0.02) continue;

        final w1 = math.sin(
          px * 0.24 - time * 2.1 + math.cos(py * 0.14 + time * 2.8) * 1.4,
        );
        final w2 = math.cos(px * 0.16 + py * 0.22 + time * 3.2);
        final plume = (w1 * 0.5 + w2 * 0.5) * 0.5 + 0.5;

        var density =
            radial * math.pow(1.0 - u, 1.05).toDouble() * (0.46 + plume * 0.86) +
            pulse * radial * (1.0 - u * 0.6) * 0.45;
        if (py >= baseY - 4.0) {
          density += 0.46 * radial;
        }
        density *= topFade;

        final threshold = _bayer4[row & 3][col & 3];
        if (density > threshold) {
          final alpha = (0.32 + (density - threshold) * 1.28)
              .clamp(0.0, dark ? 0.90 : 0.78);
          paint.color = _samplePrismColor(u, xNorm).withValues(alpha: alpha);
          canvas.drawRect(Rect.fromLTWH(px, py, dotSize, dotSize), paint);
        }
      }
    }

    // 底部清晰亮像素边界（视觉锚点，区别于普通组间细灰短线）
    for (var px = 3.0; px < w - 3.0; px += step) {
      final xNorm = (px - cx) / (w * 0.46);
      final env = (1.0 - xNorm.abs() * 0.72).clamp(0.0, 1.0);
      paint.color = _samplePrismColor(
        0.12,
        xNorm,
      ).withValues(alpha: (dark ? 0.80 : 0.72) * env);
      canvas.drawRect(Rect.fromLTWH(px, baseY, dotSize, dotSize), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BayerFluidDividerPainter old) =>
      old.time != time ||
      old.modeLerp != modeLerp ||
      old.pulse != pulse ||
      old.dark != dark;
}
