import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_text.dart';
import 'nav_contract.dart';

/// 内部共享悬停信号：让 [NavWorkspaceFluidDock] 与 [NavWorkspaceFlipSwitch]
/// 共享同一槽位悬停态，实现图标轻浮、3D 微侧倾与底部磁悬浮尾流的一体化联动。
class _WorkspaceFluidDockScope extends InheritedWidget {
  const _WorkspaceFluidDockScope({
    required this.hoverListenable,
    required super.child,
  });

  final ValueListenable<double> hoverListenable;

  static _WorkspaceFluidDockScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_WorkspaceFluidDockScope>();

  @override
  bool updateShouldNotify(covariant _WorkspaceFluidDockScope oldWidget) =>
      oldWidget.hoverListenable != hoverListenable;
}

/// 晶釉双面翻牌工作区切换令牌（星芒画框 × 羽毛钢笔）。
///
/// - 收起态（48px 导航栏）：配合 [NavWorkspaceFluidDock]（N3 磁悬浮光槽）使用，
///   彻底移除旧灰底圆角框与悬停白点；图标带与当前模式同色系的极轻色偏与暗部投影，
///   悬停时随光槽短尾流一起向上轻浮并微侧倾，点击或按 `Ctrl+Shift+M` 触发 3D Y 轴 180° 翻转。
/// - 展开态（236px 面板）：同款 3D Y 轴翻牌条，带定制图标、工作区名、斜向扫光与右侧切换提示。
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
        if (widget.expanded) {
          _sheenCtrl.forward(from: 0);
        }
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
    final dockHover = !widget.expanded
        ? _WorkspaceFluidDockScope.maybeOf(context)?.hoverListenable
        : null;
    final targetLabel = widget.mode == NavWorkspaceMode.image
        ? l.navShell_workspace_text
        : l.navShell_workspace_image;
    final tooltip = widget.tipsEnabled
        ? '${l.navShell_workspace_switchTip} → $targetLabel (Ctrl+Shift+M)'
        : '';

    final listenables = <Listenable>[
      _flipAnim,
      _hoverCtrl,
      _sheenCtrl,
      if (dockHover != null) dockHover,
    ];

    Widget animatedFace = AnimatedBuilder(
      animation: Listenable.merge(listenables),
      builder: (context, _) {
        final flipT = _flipAnim.value;
        final rawHover = dockHover != null
            ? math.max(_hoverCtrl.value, dockHover.value)
            : _hoverCtrl.value;
        final hoverT = Curves.easeOutCubic.transform(rawHover);
        final baseAngle = flipT * math.pi;
        final showingBack = baseAngle > math.pi / 2;
        // 悬停时向当前面的反方向微侧倾（收起态 14° / 展开态 4.5°），带 1.04 微放大
        final tiltSign = showingBack ? -1.0 : 1.0;
        final hoverTilt = (widget.expanded ? 0.08 : 0.245) * hoverT * tiltSign;
        final totalAngle = baseAngle + hoverTilt;
        final displayAngle = showingBack ? totalAngle - math.pi : totalAngle;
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
            sheenT: widget.expanded && _sheenCtrl.isAnimating
                ? _sheenCtrl.value
                : -1,
          ),
        );
      },
    );

    // 挂在 N3 磁悬浮光槽内时，将点击与光标热区铺满整槽（含底部发光像素槽），
    // 同时只对居中的 38×34 图标层施加 3D 翻牌旋转；D1 重心下沉 4px（bottom: 3），
    // 使 20px 满尾流自然穿过图标下缘约 1/3 背面。
    if (!widget.expanded && dockHover != null) {
      animatedFace = SizedBox.expand(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Center(child: animatedFace),
        ),
      );
    }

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
              child: animatedFace,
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
    final isFlipping = sheenT >= 0;

    // 收起态（N3 磁悬浮光槽归一化）：
    // 无任何灰底悬停框或孤立角点，采用与底部像素光槽同色系的极轻色偏图标 + 暗部微投影，
    // 仅在键盘聚焦时呈现细轮廓环。
    if (!widget.expanded) {
      final baseColor = isTextFace
          ? (c.dark ? const Color(0xFFFFF3D6) : const Color(0xFF9A4D09))
          : (c.dark ? const Color(0xFFE6F7FF) : const Color(0xFF0B47A8));
      final glyphColor = baseColor.withValues(
        alpha: (c.dark ? 0.90 : 0.92) + hoverT * (c.dark ? 0.10 : 0.08),
      );

      return Container(
        width: 38,
        height: 34,
        decoration: _focus
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: glyphColor.withValues(alpha: .55),
                  width: 1.4,
                ),
              )
            : null,
        child: Center(
          child: NavWorkspaceGlyph(
            mode: isTextFace ? NavWorkspaceMode.text : NavWorkspaceMode.image,
            size: 20,
            color: glyphColor,
            dropShadow: c.dark,
          ),
        ),
      );
    }

    // 展开态（236px 面板）：轻盈无重框的行内切换条，融入侧栏层级。
    final fg = c.ink.withValues(alpha: (c.dark ? .84 : .80) + hoverT * .16);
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
    final rect = Rect.fromLTWH(
      dx - size.width * 0.45,
      0,
      size.width * 0.9,
      size.height,
    );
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

/// 定制矢量工作区图标（星芒画框 × 羽毛钢笔）。
class NavWorkspaceGlyph extends StatelessWidget {
  const NavWorkspaceGlyph({
    super.key,
    required this.mode,
    required this.size,
    required this.color,
    this.dropShadow = false,
  });

  final NavWorkspaceMode mode;
  final double size;
  final Color color;
  final bool dropShadow;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _WorkspaceGlyphPainter(
        mode: mode,
        color: color,
        dropShadow: dropShadow,
      ),
    );
  }
}

class _WorkspaceGlyphPainter extends CustomPainter {
  const _WorkspaceGlyphPainter({
    required this.mode,
    required this.color,
    this.dropShadow = false,
  });

  final NavWorkspaceMode mode;
  final Color color;
  final bool dropShadow;

  void _paintGlyph(Canvas canvas, double s, Paint stroke, Paint fill) {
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
      canvas.drawPath(star, fill);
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
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    if (dropShadow) {
      final shadowStroke = Paint()
        ..color = Colors.black.withValues(alpha: 0.80)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5);
      final shadowFill = Paint()
        ..color = Colors.black.withValues(alpha: 0.80)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5);
      canvas.save();
      canvas.translate(0, 1.0 * s);
      _paintGlyph(canvas, s, shadowStroke, shadowFill);
      canvas.restore();
    }

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.85 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color;
    _paintGlyph(canvas, s, stroke, fill);
  }

  @override
  bool shouldRepaint(covariant _WorkspaceGlyphPainter old) =>
      old.mode != mode || old.color != color || old.dropShadow != dropShadow;
}

/// N3 · 磁悬浮光槽（Antigravity Pedestal，48px 导航栏工作区切换专用）。
///
/// 底部两行像素发射槽向上托出收束 Bayer 4×4 短尾流，轻托工作区图标底部而不侵入笔画前景；
/// 整槽共享悬停状态：悬停时图标轻浮 -2.5px、尾流升高提速、发射槽增亮；
/// 点击切换模式时平滑过渡蓝青↔暖金棱镜流彩并触发上涌脉冲波；
/// 在 `reducedMotion` 或系统关闭动画时优雅定格为静态磁悬浮光槽，不启动循环 Ticker。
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
  late final AnimationController _hoverCtrl;
  late final AnimationController _pulseCtrl;
  bool _still = false;
  bool _initialized = false;
  bool _hovered = false;
  double _phase = 1.35 * 2.4;
  double _lastClockSec = 0.0;

  @override
  void initState() {
    super.initState();
    _modeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
      value: widget.mode == NavWorkspaceMode.text ? 1.0 : 0.0,
    );
    _hoverCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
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

  void _onClockTick() {
    final nowSec = (_clock?.value ?? 0.0) * 60.0;
    var dt = nowSec - _lastClockSec;
    if (dt < 0) dt += 60.0;
    dt = dt.clamp(0.0, 0.05);
    _lastClockSec = nowSec;
    final hoverT = Curves.easeOutCubic.transform(_hoverCtrl.value);
    // 悬停时平滑提速且保持相位单调递增，避免 60s 回绕或离开悬停时的倒流跳帧
    _phase += dt * (2.4 + hoverT * 1.4);
  }

  void _syncClock() {
    if (_still) {
      _clock?.stop();
    } else {
      if (_clock == null) {
        _clock = AnimationController(
          vsync: this,
          duration: const Duration(seconds: 60),
        )..addListener(_onClockTick);
        _lastClockSec = 0.0;
      }
      if (!_clock!.isAnimating) {
        _lastClockSec = _clock!.value * 60.0;
        _clock!.repeat();
      }
    }
  }

  void _setHover(bool value) {
    if (_hovered == value) return;
    _hovered = value;
    if (_still) {
      _hoverCtrl.value = value ? 1.0 : 0.0;
    } else if (value) {
      _hoverCtrl.forward();
    } else {
      _hoverCtrl.reverse();
    }
  }

  @override
  void dispose() {
    _clock?.removeListener(_onClockTick);
    _clock?.dispose();
    _modeCtrl.dispose();
    _hoverCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final listenables = <Listenable>[
      _modeCtrl,
      _hoverCtrl,
      _pulseCtrl,
      if (_clock != null) _clock!,
    ];
    return MouseRegion(
      onEnter: (_) => _setHover(true),
      onExit: (_) => _setHover(false),
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: Listenable.merge(listenables),
                  builder: (context, _) {
                    final hoverT = Curves.easeOutCubic.transform(
                      _hoverCtrl.value,
                    );
                    final pt = _pulseCtrl.value;
                    final pulse = !_still && pt < 1.0
                        ? math.sin(pt * math.pi) * math.exp(-pt * 1.4)
                        : 0.0;
                    return CustomPaint(
                      painter: _AntigravityPedestalPainter(
                        phase: _still ? 1.35 * 2.4 : _phase,
                        modeLerp: _modeCtrl.value,
                        hover: hoverT,
                        pulse: pulse,
                        dark: c.dark,
                      ),
                    );
                  },
                ),
              ),
            ),
            Positioned.fill(
              child: _WorkspaceFluidDockScope(
                hoverListenable: _hoverCtrl,
                child: AnimatedBuilder(
                  animation: _hoverCtrl,
                  builder: (context, child) {
                    final hoverT = Curves.easeOutCubic.transform(
                      _hoverCtrl.value,
                    );
                    final liftY = _still ? 0.0 : -2.5 * hoverT;
                    return Transform.translate(
                      offset: Offset(0, liftY),
                      child: child,
                    );
                  },
                  child: widget.child,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AntigravityPedestalPainter extends CustomPainter {
  const _AntigravityPedestalPainter({
    required this.phase,
    required this.modeLerp,
    required this.hover,
    required this.pulse,
    required this.dark,
  });

  final double phase;
  final double modeLerp;
  final double hover;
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
    if (w <= 16 || h <= 16) return;

    const step = 2.0;
    const dotSize = 1.6;
    final baseY = h - 5.0;
    final cx = w * 0.5;
    final paint = Paint()..style = PaintingStyle.fill;

    // 1) 收束磁悬浮短尾流：保持 20px 满高度，轻柔穿过下沉后的图标下缘背面
    final plumeHeight = 20.0 + hover * 6.0 + pulse * 8.0;
    final topY = baseY - plumeHeight;
    final startPy = math.max(8.0, (topY / step).floor() * step);

    var row = 0;
    for (var py = startPy; py < baseY; py += step, row++) {
      final u = (baseY - py) / plumeHeight;
      if (u < 0.0 || u > 1.0) continue;
      final coneHalf = 15.0 - u * 4.5;
      var col = 0;
      for (var px = 6.0; px < w - 6.0; px += step, col++) {
        final xDist = (px - cx).abs() / coneHalf;
        if (xDist >= 1.0) continue;
        final xNorm = (px - cx) / 16.0;
        final radial = 1.0 - xDist * xDist;
        final w1 = math.sin(px * 0.30 - phase + py * 0.22);
        final w2 = math.cos(px * 0.22 + py * 0.26 + phase * 1.4167);
        final plume = (w1 * 0.5 + w2 * 0.5) * 0.5 + 0.5;
        final density =
            radial *
                math.pow(1.0 - u, 1.15).toDouble() *
                (0.55 + plume * 0.75 + hover * 0.26) +
            pulse * radial * 0.40;

        final threshold = _bayer4[row & 3][col & 3];
        if (density > threshold) {
          final alpha = (0.35 + (density - threshold) * 1.30)
              .clamp(0.0, dark ? 0.94 : 0.80);
          paint.color = _samplePrismColor(u, xNorm).withValues(alpha: alpha);
          canvas.drawRect(Rect.fromLTWH(px, py, dotSize, dotSize), paint);
        }
      }
    }

    // 2) 底部双行发光像素发射槽（视觉底座兼分组锚点）
    for (var rOff = 0; rOff < 2; rOff++) {
      final py = baseY + rOff * 2.0;
      final margin = rOff == 0 ? 8.0 : 11.0;
      for (var px = margin; px < w - margin; px += step) {
        final xNorm = (px - cx) / 16.0;
        final env = (1.0 - xNorm.abs() * 0.55).clamp(0.0, 1.0);
        final baseAlpha =
            (rOff == 0 ? 0.92 : 0.48) + hover * (rOff == 0 ? 0.08 : 0.14);
        final alpha = (baseAlpha * env).clamp(0.0, dark ? 1.0 : 0.88);
        paint.color = _samplePrismColor(
          rOff == 0 ? 0.18 : 0.04,
          xNorm,
        ).withValues(alpha: alpha);
        canvas.drawRect(Rect.fromLTWH(px, py, dotSize, dotSize), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AntigravityPedestalPainter old) =>
      old.phase != phase ||
      old.modeLerp != modeLerp ||
      old.hover != hover ||
      old.pulse != pulse ||
      old.dark != dark;
}
