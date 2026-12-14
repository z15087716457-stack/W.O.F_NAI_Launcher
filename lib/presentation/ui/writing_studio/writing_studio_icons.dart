import 'package:flutter/material.dart';

import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_svg_icon.dart';
import '../kit/ui_text.dart';

/// 写作工坊的线性图标，按 24px 网格绘制。
abstract final class WritingGlyphs {
  static const volume =
      'M6 3h13v18H6q-2 0-2-2V5q0-2 2-2M4 19q0-2 2-2h13M11 3v8l2.5-2 2.5 2V3';
  static const _frame = 'M5 4h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V6q0-2 2-2';
  static const _panel = '$_frame M9 4v16';
  static const collapse = '$_panel M16.5 9l-3 3 3 3';
  static const expand = '$_panel M14 9l3 3-3 3';
  static const split = '$_frame M12 4v16';
  static const style = 'M3 7h5m4 0h9M8 5v4h4V5zM3 17h9m4 0h5M12 15v4h4v-4z';
  static const mention =
      'M16 8v6a2.75 2.75 0 0 0 5.5 0v-2a9.5 9.5 0 1 0-5.5 8.6M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0';
  static const history = 'M3 11a9 9 0 1 1 3 8M3 5v6h6M12 7v6l4 2';
}

/// 写作工坊「主笔」原创矢量图标（方案 A · 经典钢笔尖）：
/// 对齐 StudioIcons 24×24 网格、1.7px 线宽、圆端帽规范，14px 顶栏仍清晰利落。
class WritingWriterIcon extends StatelessWidget {
  const WritingWriterIcon({super.key, this.size = 14, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final effective = color ?? IconTheme.of(context).color ?? context.ui.ink;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _WritingWriterIconPainter(color: effective),
      ),
    );
  }
}

class _WritingWriterIconPainter extends CustomPainter {
  const _WritingWriterIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 24.0;
    final sy = size.height / 24.0;
    canvas.save();
    canvas.scale(sx, sy);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    // 握环（斜 45° 笔领）
    final collar = Path()
      ..moveTo(14.2, 5.2)
      ..lineTo(18.8, 9.8)
      ..lineTo(20.4, 8.2)
      ..arcToPoint(
        const Offset(20.4, 6.5),
        radius: const Radius.circular(1.2),
        clockwise: false,
      )
      ..lineTo(17.5, 3.6)
      ..arcToPoint(
        const Offset(15.8, 3.6),
        radius: const Radius.circular(1.2),
        clockwise: false,
      )
      ..close();
    canvas.drawPath(collar, stroke);

    // 钢笔尖外廓
    final nib = Path()
      ..moveTo(14.2, 5.2)
      ..lineTo(7.8, 9.4)
      ..lineTo(3.5, 20.5)
      ..lineTo(14.6, 16.2)
      ..lineTo(18.8, 9.8);
    canvas.drawPath(nib, stroke);

    // 笔缝与气孔
    canvas.drawLine(const Offset(3.5, 20.5), const Offset(10.3, 13.7), stroke);
    canvas.drawCircle(const Offset(11.5, 12.5), 1.4, stroke);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WritingWriterIconPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// 写作工坊「资料员」原创矢量图标（方案 D · 馆藏三册书架）：
/// 两本直立 + 一本轻倚的书架剪影，呼应「资料员常驻图书馆维护索引」意象。
class WritingArchivistIcon extends StatelessWidget {
  const WritingArchivistIcon({
    super.key,
    this.size = 14,
    this.color,
  });

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final effective = color ?? IconTheme.of(context).color ?? context.ui.ink;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _WritingArchivistIconPainter(color: effective),
      ),
    );
  }
}

class _WritingArchivistIconPainter extends CustomPainter {
  const _WritingArchivistIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 24.0;
    final sy = size.height / 24.0;
    canvas.save();
    canvas.scale(sx, sy);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    // 书架底线
    canvas.drawLine(const Offset(3.5, 19.5), const Offset(20.5, 19.5), stroke);

    // 左一高册 + 书脊饰线
    final book1 = Path()
      ..moveTo(5.0, 19.5)
      ..lineTo(5.0, 5.5)
      ..arcToPoint(
        const Offset(6.0, 4.5),
        radius: const Radius.circular(1.0),
      )
      ..lineTo(8.5, 4.5)
      ..arcToPoint(
        const Offset(9.5, 5.5),
        radius: const Radius.circular(1.0),
      )
      ..lineTo(9.5, 19.5);
    canvas.drawPath(book1, stroke);
    canvas.drawLine(const Offset(5.0, 8.5), const Offset(9.5, 8.5), stroke);

    // 中间立册
    final book2 = Path()
      ..moveTo(9.5, 19.5)
      ..lineTo(9.5, 7.5)
      ..arcToPoint(
        const Offset(10.5, 6.5),
        radius: const Radius.circular(1.0),
      )
      ..lineTo(13.0, 6.5)
      ..arcToPoint(
        const Offset(14.0, 7.5),
        radius: const Radius.circular(1.0),
      )
      ..lineTo(14.0, 19.5);
    canvas.drawPath(book2, stroke);

    // 右侧轻倚斜册
    final book3 = Path()
      ..moveTo(14.0, 19.5)
      ..lineTo(16.1, 6.9)
      ..arcToPoint(
        const Offset(17.3, 6.1),
        radius: const Radius.circular(1.0),
      )
      ..lineTo(19.3, 6.5)
      ..arcToPoint(
        const Offset(20.1, 7.7),
        radius: const Radius.circular(1.0),
      )
      ..lineTo(18.0, 19.5);
    canvas.drawPath(book3, stroke);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WritingArchivistIconPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// 写作工坊左上角双态引擎切换胶囊：`[ Pi | NAI ]`
/// 固定于左侧栏最顶部，切换 Pi 双代理写作框架与 NovelAI 官方小说续写零跳动。
class WritingEngineSwitchPill extends StatelessWidget {
  const WritingEngineSwitchPill({
    super.key,
    required this.mode,
    required this.onSelect,
  });

  final WritingEngineMode mode;
  final ValueChanged<WritingEngineMode> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      key: const Key('writing-engine-switch-pill'),
      height: 30,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: c.dark ? const Color(0xFF0E0E10) : c.control,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: _EngineSegmentOption(
              key: const Key('writing-engine-opt-pi'),
              assetPath: 'assets/icons/pi-icon.svg',
              label: 'Pi 写作',
              active: mode == WritingEngineMode.pi,
              onTap: () => onSelect(WritingEngineMode.pi),
            ),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: _EngineSegmentOption(
              key: const Key('writing-engine-opt-nai'),
              assetPath: 'assets/icons/novelai-icon.svg',
              label: 'NAI 续写',
              active: mode == WritingEngineMode.nai,
              onTap: () => onSelect(WritingEngineMode.nai),
            ),
          ),
        ],
      ),
    );
  }
}

class _EngineSegmentOption extends StatefulWidget {
  const _EngineSegmentOption({
    super.key,
    required this.assetPath,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String assetPath;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  State<_EngineSegmentOption> createState() => _EngineSegmentOptionState();
}

class _EngineSegmentOptionState extends State<_EngineSegmentOption> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final fg = widget.active
        ? c.ink
        : (_hover ? c.ink.withValues(alpha: 0.85) : c.muted);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          decoration: BoxDecoration(
            color: widget.active
                ? (c.dark ? const Color(0xFF232428) : c.panel)
                : (_hover
                      ? c.hover.withValues(alpha: 0.55)
                      : Colors.transparent),
            borderRadius: BorderRadius.circular(6),
            border: widget.active
                ? Border.all(
                    color: c.dark
                        ? const Color(0xFF3A3C42)
                        : c.strong.withValues(alpha: 0.7),
                  )
                : null,
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              UiSvgIcon.asset(
                widget.assetPath,
                size: 12.5,
                colorFilter: ColorFilter.mode(fg, BlendMode.srcIn),
                excludeFromSemantics: true,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    11.5,
                    weight: widget.active ? FontWeight.w600 : FontWeight.w500,
                    color: fg,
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
