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
